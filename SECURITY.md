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
- A crafted note: only `http`, `https` and `mailto` links open, and a link to a note can only show or make a note.
  Extreme nesting or length neither crashes nor blocks the parser (tested).
- A crafted image or web page: notes show only images from their own folder, never from the network or through a link, with
  limits on size and pixels. Pasted HTML is read without loading anything.
