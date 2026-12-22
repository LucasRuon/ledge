**English** | [Português](README.pt-BR.md)

<div align="center">

<img src="docs/images/icon.png" width="128" alt="Ledge icon">

# Ledge

**A shelf for everything you drag.**

Park files, text and links at the edge of your screen while you get where you're going.<br>
A native macOS app built with Swift, SwiftUI and Liquid Glass.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-111?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-1f6bfa)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Version 0.5.1](https://img.shields.io/badge/version-0.5.1-blue)
![MIT license](https://img.shields.io/badge/license-MIT-green)

**[Website](https://lucasruon.github.io/ledge/)** · **[Download](https://github.com/LucasRuon/ledge/releases/latest)**

</div>

> **Status:** early preview (0.5). The name is a working title.

## Why

Drag and drop on the Mac breaks down when the destination is far away: another
Space, a full-screen app, a folder buried three windows deep. You end up holding
the mouse button while juggling windows. Ledge gives the item somewhere to rest.

1. **Start dragging** anything. Ledge slides in at the edge of the screen.
2. **Drop it** on the shelf. Your mouse is free.
3. Go wherever you need and **drag it out** again.

## Features

- **Native Liquid Glass** shelf that follows you across Spaces and full-screen apps.
- **Out of the way when empty:** hidden until you drag something, then on screen until you take
  everything off (or hidden between drags too, if you prefer). Light, dark or system appearance.
- **Shows up your way:** when a drag starts, next to the pointer, only at the screen
  edge, or only with a keyboard shortcut. Left or right; top, center or bottom; three sizes.
- **Holds anything:** files and folders (by reference, so they stay where they are),
  images and file promises from apps like Photos, text snippets and web links.
- **Stacks:** files dropped together travel together. Split or merge any time.
- **Quick Look** previews, Open With, Show in Finder, Copy and Share. Force click does what you
  choose (Quick Look, select all, show in Finder or pin), with optional haptic feedback.
- **Window menu** right on the shelf: position (edge × top/center/bottom) and size (small,
  regular, large; grow with items or stay sized for three).
- **Pin** items so they stay after you drag them out or remove everything. **⌘Z** restores.
- **Rename, Move to… and Copy to…** right from the shelf.
- **Many ways in:** Services menu (“Add to Ledge”), Finder's *Open With › Ledge*, drops on the
  menu bar icon, **⌘V** on the shelf, or press **⌘C twice** anywhere (optional), photos and scans
  from your **iPhone or iPad** (Continuity Camera), PDFs from any **print dialog** (PDF Service),
  and **Share › Ledge** from any app's share menu.
- **Shortcuts actions:** add files, text, links or the clipboard, show, hide, restore, clear and
  get the shelf's files from the Shortcuts app, Spotlight or Siri.
- **Drag out your way:** hold fn while dropping to keep (or remove) the item this once, and
  optionally offer images as PNG or JPEG too.
- **Recordable shortcut** to show or hide the shelf.
- **Ignored apps** and a hold key (fn or Shift) to keep the shelf away.
- **English and Portuguese (Brazil).** Follows macOS or your choice in Settings.
- **VoiceOver:** every item is read by what it is (file, stack, text or link; pinned), with open,
  Quick Look, show in Finder, copy, pin, split and remove as actions.
- **Private:** no analytics, no accounts, no network access. The only exception is an optional,
  off-by-default daily check that asks GitHub for the latest release; Ledge never installs anything itself.

### Keyboard (when the shelf is focused)

| Key | Action |
|---|---|
| Space | Quick Look |
| Return | Open |
| ⌘C / ⌘V | Copy item / add from clipboard |
| Delete | Remove |
| ⌘Z | Restore removed items |
| ↑ ↓ | Move selection |
| Esc | Hide |

The global shortcut to show or hide the shelf is <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd> by default.

## Install

Download the [latest release](https://github.com/LucasRuon/ledge/releases/latest), open the .dmg and drag
**Ledge** to Applications. Previews are not notarized yet: the first time, macOS blocks the app;
open **System Settings › Privacy & Security** and click **Open Anyway**.

Or build it yourself (Xcode 26 or later):

```sh
git clone https://github.com/LucasRuon/ledge
cd ledge
./scripts/build.sh --install   # builds build/Ledge.app and copies it to /Applications
./scripts/build.sh --test      # runs the built-in self test
bash Tests/signing-tests.sh    # tests the certificate script and signing choices (temporary keychains)
./scripts/screenshots.sh       # retakes the website screenshots (asks for Screen Recording once)
```

## Automation

In the **Shortcuts** app, search for “Ledge”: *Add Files to Ledge*, *Add Text to Ledge*,
*Add Link to Ledge*, *Add Clipboard to Ledge*, *Show Ledge*, *Hide Ledge*, *Restore Removed Items*,
*Clear Ledge* and *Get Files from Ledge*. “Show Ledge”, “Add clipboard to Ledge” and
“Restore removed items in Ledge” also work from Spotlight and Siri without any setup.

Ledge also answers `ledge://` links, for scripts and launchers:

| URL | Does |
|---|---|
| `ledge://show` · `hide` · `toggle` | Show, hide or toggle the shelf |
| `ledge://add?text=Hello` | Add a text snippet |
| `ledge://add?url=https://example.com` | Add a link |
| `ledge://add?path=/path/a&path=/path/b` | Add existing files (several become a stack) |
| `ledge://clipboard` | Add what's on the clipboard |
| `ledge://restore` · `clear` | Restore removed items · remove unpinned items |

From the terminal: `open -a Ledge file.pdf` or `open "ledge://add?text=Hi"`.

## Releasing

Bump `CFBundleShortVersionString` (and `CFBundleVersion`) in `Resources/Info.plist` and add
`docs/releases/<version>.md` in the same pull request. The pull request check builds a test DMG;
once merged, GitHub Actions builds the DMG signed with the "Ledge" certificate and publishes the
release. The certificate comes from two repository secrets, set once from the files made by
`scripts/make-signing-cert.sh`:

```sh
base64 -i ~/Documents/Ledge-assinatura/ledge-assinatura.p12 | gh secret set LEDGE_SIGN_P12
gh secret set LEDGE_SIGN_P12_PASSWORD < ~/Documents/Ledge-assinatura/ledge-assinatura-senha.txt
```

## How it works

- A global mouse monitor (no Accessibility permission needed) notices the button going
  down in other apps; while it stays down, Ledge checks whether the system *drag
  pasteboard* changed. That only happens for a real drag with content.
- The shelf is a non-activating `NSPanel` hosting SwiftUI with `glassEffect`.
- Files are stored as bookmarks, so they keep working after a rename or move.
- Data without a file (an image from a browser, a promised file) is saved under
  `~/Library/Application Support/Ledge/Inbox` and cleaned up when no longer used.
- The Share extension is sandboxed. It opens shared files with Ledge (like *Open With*) and
  hands links, text and images over through a private pasteboard.
- Shortcuts actions are App Intents. `scripts/build.sh` asks the compiler for constant values
  and runs Xcode's `appintentsmetadataprocessor`, as an Xcode build would.

## Roadmap

- Signed and notarized releases.

## Credits

Inspired by the shelf-app category on macOS. Ledge is an independent, original
implementation; research notes are in [docs/research](docs/research/yoink-teardown.md).

## License

[MIT](LICENSE)
