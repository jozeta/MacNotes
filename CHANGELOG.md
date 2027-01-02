# Changelog

All notable changes to MacNotes are listed here, newest first.

## Unreleased

## 0.7.0 (2027-01-02)

- New effects in Settings → Note Style: how see-through the paper of Mac and Glass is, whether what is behind it is blurred, and how much
  Glass, Realistic and Slate shine.
- If notes look solid for a moment when you change desktops, turn off the blur: macOS draws it, and seems to be late with it then.
- "Make all notes transparent" is now "Fade all notes that are not in use", and "Transparent" in the ⋯ menu is "Fade When Not in Use".
  They work as before, and there is a new strength, Extra Strong.
- The General and Note Style settings and Markdown Help scroll, so that they fit on a small screen.
- A note keeps its colour, label, alarm and position when its file is renamed while MacNotes is closed. When a file is gone, they are kept
  for 30 days in case it comes back.
- Characters that are still being composed, such as an accent or Japanese text, are kept when you quit, hide the note or put it in the trash.
- Bold, italic, strikethrough, highlight and code work on a selection that has the style in part, without extra symbols.
- Bold text that starts or ends with an italic word is shown as it should be, also when it is pasted from a web page.
- An image in a note is one character for all keys, so ⌥⌫ no longer deletes a part of its hidden address.
- Choosing a group, or a Focus that starts, also hides notes of other groups that you had opened just before.
- The library: ⌘F always goes to the search field, and the sidebar keeps the keyboard when you go through it with the arrow keys.
  Searching finds words that are only partly bold or italic, such as "fresh milk" in "**fresh** milk".
- Alarms: a repeating one keeps its time of day in another time zone, rings once in the night when the clocks are set back, and does not
  start in the weekend when it repeats Monday to Friday.
- Hide All also keeps a note hidden that is ringing, until it rings again. An alarm that repeats does that at its next time.
- Tidy Up includes notes that are mostly off the screen, and can be chosen again when there are new notes.
- Fit to Text while an alarm rings no longer leaves the note too high.
- Undo takes back a tick in a locked note.
- With several parts selected, formatting and Paste as Plain Text change all of them.
- Check for Updates… always shows the window, also while an update is being installed.
- Restore Standard Groups brings back as many as there is room for.
- Links follow when a title changes because it holds a link itself.
- Copying to other apps: lists keep their levels with any indentation, and no text is lost at a soft line break.
- `install-app.sh` takes a relative folder from where you start it.

## 0.6.1 (2026-12-31)

- A very long note no longer stops MacNotes at every start. Above 250,000 characters, 10,000 lines or 50,000 Markdown symbols a note shows
  its beginning, says so, and cannot be changed there. Its file stays as it is, and a note cannot grow beyond that while you write.
- When another app fills the notes folder, MacNotes reads your own notes first and leaves out what is too much. The library says how
  many files were left out. They are not changed.
- A `library.json` that is too large is set aside, like a damaged one, instead of keeping MacNotes from starting.
- Images that take long to open are loaded one after the other, while the rest of the app keeps working.
- Pasting a link with a very long address over many lines gives plain text, instead of filling the memory.
- Renaming a note and opening its menu are fast, also when another note has a very large number of links.
- Text with very many accents on one letter no longer stops the app, also when you search the library.
- Many files that cannot be read are one message in the library, instead of one line each.
- Show in Finder selects the notes folder instead of opening it, so that it can never start something that was put in its place.
- An update never replaces a newer version that is installed already, and the download page is not offered when files of an update are
  missing on GitHub.
- The service New MacNotes Note makes at most 10 notes a minute, and like New Note from Clipboard and the actions for
  Shortcuts none that is too long to be changed.
- Pictures that no note uses are taken out of the notes folder before they go to the Trash, so another app cannot swap them for other files.
  Put Back in Finder returns a picture to its notes at the next start of MacNotes.

## 0.6.0 (2026-12-31)

- Seven new themes. Glass, Window, Widget, List and Page look like parts of the Mac, and are dark when the Mac is. Slate is a dark note
  with light text, and Kraft is light packing paper held by a strip of tape.
- Widget and List show how many boxes are ticked or left, Page shows when the note was last changed, and Window has the title and the
  buttons of a window.
- A note can be on one desktop of Mission Control only: Show On in its ⋯ menu. Settings → General decides for new notes. The note is there
  again after a restart, and is shown on all desktops if its desktop is removed.
- Notes in the position Normal Window are now also on all desktops, unless you choose one for them.
- When another app makes the file of a note larger than 10 MB, what you write in MacNotes is still saved. The large file is kept under
  another name.
- A note with many large photos shows all of its 100 images. The last ones are less sharp.
- A note or picture that could not be read for a moment is tried again, and a disk error while the folder is read no longer hides notes.
- `library.json` cannot be a link. MacNotes says so at the start, and changes nothing. Before, the first save replaced the link.
- Deleting a note with many images is fast, also when there are many other notes.

## 0.5.1 (2026-12-31)

- Text made to freeze the app, such as thousands of empty lines or one endless line, no longer does.
- MacNotes only uses a real `Notes` folder and a real `Images` folder in it. If another app puts a link in their place, nothing is read,
  written or deleted there, also when it does so at the last moment.
- Deleting a note deletes only images that MacNotes saved itself. Pictures that you put in the folder stay.
- A file larger than 10 MB is not opened as a note, and a note does not grow larger than that. MacNotes says so, and changes nothing.
- A note shows at most 100 images. The rest stay as text.
- Files that did not change are not read again, so many or long notes take less time.
- Copied links are written correctly for other apps when their address has unusual characters.
- The update window links to what is new on GitHub instead of showing it, because that text is not signed.

## 0.5.0 (2026-12-31)

- A label can be given by itself: when every box in a note is ticked, or when its alarm rings. Choose it with the sliders next to a
  label in Settings → Labels. When a box is cleared again, the label from before comes back. An alarm that the note has stays.
- A date in the line you are writing shows a button that sets an alarm for it. Can be turned off in Settings → General.
- Lock Note in the ⋯ menu: the text cannot be changed, but its boxes can be ticked.
- Groups are your own: add, rename and delete them in Settings → Groups. Notes in Work and Home stay there.
- The Focus filter lets you choose any of your groups. **If you use it, choose the group there again after this update.**
- New Note, Add to Note and Show Note for Apple's Shortcuts app.
- Transparent in the ⋯ menu, or for all notes in Settings → Note Style, where you also choose how much.
- Links between notes: `[[Title]]`. Linked From in the ⋯ menu lists the notes that link to this one, and links follow a changed title.
- ⌥⌘O opens the link at the cursor.
- The download is signed by the developer and notarised by Apple, so macOS no longer stops it the first time.

## 0.4.2 (2026-12-31)

- One damaged value in `library.json` no longer resets the colours, positions, labels and alarms of all notes. Only that value is
  reset, the library window says so, and a copy of the damaged file is kept.
- Pressing ⌘N while MacNotes says that your notes could not be read no longer makes it crash.
- When a second alarm goes off just after another, its sound is no longer cut short.
- A small note grows while its alarm rings, so that a large first line is not cut off. Afterwards it gets its size back.
- Very long notes are faster to work with: their title and checkboxes no longer take a second or more to read.

## 0.4.1 (2026-12-31)

- When a label is changed or removed, what it set on the note goes back to your default settings, instead of to how the note was before.
  Also for notes that got the label before you chose its properties. What you changed yourself since stays,
  unless it is the same as what the label sets.
- An alarm that a label set is removed with the label, unless you have changed or snoozed it.

## 0.4.0 (2026-12-30)

- Labels can set properties of a note: its position, colour, group and alarm, and whether it is pinned or folded. Choose them with the
  sliders next to a label in Settings → Labels. A note goes back to how it was when it loses the label.
- Choosing a custom alarm for a note no longer brings the library or settings in front of other apps.
- The library no longer stays filtered by a label that you have deleted.

## 0.3.1 (2026-12-30)

- A label no longer pushes the text of a note down. The lines beside the ribbon are indented instead.
- The ribbon is matt instead of shiny.
- Notes that are always on top no longer cover the settings, the library, the update window and other windows of MacNotes while you
  use them.
- A note that was put on top because it follows an app goes back to the desktop when you choose Any App again.

## 0.3.0 (2026-12-30)

The first released version.

- Labels: a coloured ribbon across the corner of a note, such as Urgent or In Progress. Change the five labels or make your
  own in Settings → Labels. The library shows them and can filter by them.
- The time of an alarm is shown on the same ribbon, which turns red when it rings. Set Alarm is now in the Label menu.
- Fold a note to its title: double-click its top, or press ⌥⌘F.
- Fit a note to its text: double-click its bottom right corner, or press ⌥⌘T.
- New MacNotes Note in the Services menu of other apps makes a note of the selected text.
- Snooze an alarm for ten minutes, or let it repeat every day, Monday to Friday, or every week.
- Show a note only while a certain app is in front.
- Highlight text with `==two equals signs==` or ⇧⌘H.
- Pin notes to the top of the library, and filter by colour, alarm or open checkboxes.
- Open Tasks in the library lists every checkbox that is not ticked.
- Pictures in notes: paste them or drop image files. They are saved in `Notes/Images`.
- Tidy Up Notes puts the visible notes in columns, and can be undone.
- Work and Home groups, chosen in the menu bar menu or by a Focus filter.
- Copy and paste keep the formatting between notes and other apps. ⇧⌥⌘V pastes only the text.
- Notes stuck to the desktop stay below all app windows, also when you click them.

## 0.2.0 (2026-12-30)

The first version you can use. Not released by itself.

- The app lives in the menu bar, with frameless notes that are saved as plain `.md` files.
- Notes stick to the desktop unless you choose Always on Top or Normal Window in the note's ⋯ menu.
- Alarms on notes, and a background colour per note.
- Markdown is styled while you type, with checkboxes you can click.
- Four themes (Mac, Realistic, Cartoon and Notebook), font, text size and shadow for all notes, in a Settings window.
  Bold is visible also in fonts that have only one weight.
- Drag the bottom right corner of a note to resize it. The text keeps its size.
- Hide All Notes, and global shortcuts for new note (⌃⇧N), hide or show all (⌃⇧H) and library (⌃⇧L). They can be
  changed or turned off in Settings.
- Faded text keeps a readable contrast on every note colour, and everything has a name for VoiceOver.
- Right-click in a note to format text: bold, italic, headings, lists, checkboxes, links and more.
- MacNotes looks for a new version at startup and offers to install it. You can turn this off in Settings, or check
  yourself from the menu.
- Markdown Help in the menu: everything you can write in a note, with examples and keys.
- A setting for the padding around the text, from small to extra large.
- An About page in Settings, and open at login (in the installed app).
- Notes return to their display when it is connected again.
- `install-app.sh` builds MacNotes and installs it in the Applications folder.
- Settings for word wrap (on by default) and for the default colour of new notes, which can be any colour.
- A notes library with search, hidden notes and the trash. Press ⌘F in a note to search all of them.

## 0.1.0 (2026-12-30)

- Project created.
