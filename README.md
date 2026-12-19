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
![Version 0.1.0](https://img.shields.io/badge/version-0.1.0-blue)
![MIT license](https://img.shields.io/badge/license-MIT-green)

**[Website](https://lucasruon.github.io/ledge/)** · **[Download](https://github.com/LucasRuon/ledge/releases/latest)**

</div>

> **Status:** early preview (0.1). The name is a working title.

## Why

Drag and drop on the Mac breaks down when the destination is far away: another
Space, a full-screen app, a folder buried three windows deep. You end up holding
the mouse button while juggling windows. Ledge gives the item somewhere to rest.

1. **Start dragging** anything. Ledge slides in at the edge of the screen.
2. **Drop it** on the shelf. Your mouse is free.
3. Go wherever you need and **drag it out** again.

## Features

- **Native Liquid Glass** shelf that follows you across Spaces and full-screen apps.
- **Shows up your way:** when a drag starts, next to the pointer, only at the screen
  edge, or only with a keyboard shortcut. Left or right; top, center or bottom; three sizes.
- **Holds anything:** files and folders (by reference, so they stay where they are),
  images and file promises from apps like Photos, text snippets and web links.
- **Stacks:** files dropped together travel together. Split or merge any time.
- **Quick Look** previews, Open With, Show in Finder, Copy and Share.
- **Pin** items so they stay after you drag them out or remove everything. **⌘Z** restores.
- **Services menu** (“Add to Ledge”) and **⌘V** to add what's on the clipboard.
- **Ignored apps** and a hold key (fn or Shift) to keep the shelf away.
- **English and Portuguese (Brazil).** Follows macOS or your choice in Settings.
- **Private:** no network access, no analytics, no accounts.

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

Download the latest release, or build it yourself (Xcode 26 or later):

```sh
git clone https://github.com/LucasRuon/ledge
cd ledge
./scripts/build.sh --install   # builds build/Ledge.app and copies it to /Applications
./scripts/build.sh --test      # runs the built-in self test
```

## How it works

- A global mouse monitor (no Accessibility permission needed) notices the button going
  down in other apps; while it stays down, Ledge checks whether the system *drag
  pasteboard* changed. That only happens for a real drag with content.
- The shelf is a non-activating `NSPanel` hosting SwiftUI with `glassEffect`.
- Files are stored as bookmarks, so they keep working after a rename or move.
- Data without a file (an image from a browser, a promised file) is saved under
  `~/Library/Application Support/Ledge/Inbox` and cleaned up when no longer used.

## Roadmap

- Shortcuts (App Intents): add, get and clear items.
- Share extension and Finder Quick Action.
- Custom shortcut recorder; rename/move from the shelf.
- Signed and notarized releases.

## Credits

Inspired by the shelf-app category on macOS. Ledge is an independent, original
implementation; research notes are in [docs/research](docs/research/yoink-teardown.md).

## License

[MIT](LICENSE)
