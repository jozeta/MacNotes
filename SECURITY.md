# Security Policy

## Reporting a vulnerability

Please **do not open a public issue** for security problems.

If this project is hosted on GitHub, report it privately through the repository's **Security** tab
→ **Report a vulnerability**. Include what you found, how to reproduce it, and the impact you expect.

This is a personal project maintained in spare time. You can expect an acknowledgement within a
week, and fixes as soon as practical.

## Supported versions

Only the latest version on the `main` branch receives security fixes.

## Threat model

### Assets

The user's data and settings, and the developer's update key (in the Keychain of the developer's Mac, never in the app or the repo).

### Untrusted input

Note files changed by other apps, pasted or dropped text, HTML, RTF and images, text sent by the service or the Shortcuts app, links in notes, and what GitHub answers.

### Trust boundaries

The app ↔ its notes folder, which other apps can change, and GitHub, where updates come from. The app is not sandboxed.

### Top risks

- A false update: archives are signed (Ed25519) together with their version, and checked before they are unpacked.
  The description of a release is not signed, so the app does not show it.
  A version is compared with the app on the disk just before it is replaced.
- A crafted note: only `http`, `https` and `mailto` links open, and a link to a note can only show or make a note.
  Extreme nesting or length neither crashes nor blocks the parser (tested). A note is at most 10 MB and shows at most 100 images, together at most 100 million pixels.
  Of a long text only the beginning is shown, images that take long are loaded in turns, and long links in pasted text are not repeated.
- Another app that may write in the notes folder and nowhere else: MacNotes opens that folder without following links and reaches every
  file through the opened folder, so a link cannot make it read, write or delete elsewhere. macOS moves an unused image to the
  Trash by its path, so the image is moved out of the notes folder first.
- Files that fill the notes folder: at most 20,000 notes and 200 MB are read, half of that for files that came from
  elsewhere, also after they were saved in the library.
- Another app that calls the service again and again: at most 10 notes a minute.
- A crafted image or web page: notes show only images from their own folder, never from the network or through a link, with
  limits on size and pixels. Pasted HTML is read without loading anything.
