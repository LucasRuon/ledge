# Yoink teardown (research notes)

Internal research used to scope an **original** app. Nothing here (code, art, copy) is
copied into Ledge; the goal is to understand the *problem space* and the *mechanisms*.

Target: `/Applications/Setapp/Yoink.app` — Yoink 3.7.7 (build 2026.12.04), Setapp
edition, `at.EternalStorms.Yoink-setapp`, universal (arm64 + x86_64), min macOS 12.

Legend: **[O]** observed in the shipped bundle · **[I]** inferred · **[?]** unknown / not yet verified at runtime.

## 1. What it is

**[O]** A menu bar utility (`LSUIElement = true`) described in its own strings as a
"file and snippet shelf": a floating window that temporarily holds anything you drag
or copy, so you can free the mouse, navigate (windows, Spaces, full-screen apps) and
then drag the item out again at the destination.

## 2. Feature inventory

### Shelf window
- **[O]** Appears automatically, three modes (pref strings + intro videos
  `0_dragstarts`, `1_atmouseloc`, `2_atedge`):
  1. when a drag starts,
  2. when a drag starts, at the cursor position,
  3. when dragging to the edge of the screen.
- **[O]** Or not automatically: a global keyboard shortcut toggles it
  (`KeyboardShortcuts` package; default stored as key code 96 = F5).
- **[O]** Hold **fn** or **shift** during a drag to suppress (or invert) auto-show.
- **[O]** Position: left/right edge × top/center/bottom.
- **[O]** Size: Smallest, Default (3 files), Biggest, Adjust automatically.
- **[O]** Per-app exclusions: "Ignored Applications" — no auto-show while those apps are frontmost.
- **[O]** Uses a glass container view (`ESSGlassEffectViewContainerView`, `ESSVisualEffectView`).

### Items
- **[O]** Accepts files, folders, packages, text snippets, links (`.webloc`, optional
  favicons fetched online), images, color swatches, Photos (Live Photo video, RAW,
  bursts), file promises (`NSFilePromiseReceiver`), Safari downloads.
- **[O]** Files are kept **by reference** (bookmark data), not copied — a warning
  appears if a referenced file is moved to the Trash ("does not back them up").
- **[O]** Optionally resolves alias files to their destination on add.
- **[O]** Thumbnails via Quick Look (`QuickLookThumbnailing`) or plain icons.
- **[O]** **Stacks**: several files dropped together become one stack; can be split
  up, or selected items merged into a stack.
- **[O]** **Pin/lock** items so "remove all" and auto-removal skip them.

### Dragging out
- **[O]** "Remove items when dragged out" (default on), invertible with a modifier
  while dragging.
- **[O]** For pasteboard data: "Receiving apps pick their preferred data type" /
  "Data is provided in addition to the dragged, original file".

### Item actions (context menu, `dragWindow.strings`)
Quick Look · Open With · Show in Finder · Share · Copy · Copy to… · Rename or Move… ·
Pin/unpin · Merge selected into stack · Remove from list · Remove all ·
Restore last removed files (also long-press the remove button).

### Input channels
- **[O]** Services menu: "Add Selected Files/Text to …" (NSServices, ⌃⌥⌘X).
- **[O]** Clipboard: "Add from Clipboard", or double-press ⌘C to save the clipboard.
- **[O]** Shortcuts (Intents): Add files, Get files, Remove all (optionally locked),
  Restore previously removed, Save clipboard contents.
- **[O]** Share extension for web URLs, PopClip and Alfred extensions, Finder Quick
  Action (Automator), "Send PDFs from print dialogs" (PDF Services alias).
- **[O]** URL schemes `essyoinkmac`, `atEternalStormsYoinkMac`.
- **[O]** Force-click a file: pin / reveal / select all; haptic feedback on drop.

### Extras (out of scope for Ledge v0.x)
- Clipboard history + WidgetKit widget (the author already has *Prancheta* for this).
- Handoff to the iOS app, licensing/Setapp/App Store checks, review prompts.

## 3. Mechanisms

| Concern | Evidence | Reading |
|---|---|---|
| Detecting a drag anywhere | `addGlobalMonitorForEventsMatchingMask:handler:`, `changeCount`, class `ESSCheckPasteboardWindow`, pref key `useAutoDragRecognition` | **[I]** Global mouse monitor (left-mouse-dragged) + compare the drag pasteboard's `changeCount` to know a real drag with content began. Global *mouse* monitors need no Accessibility permission. |
| Holding files | `bookmarkDataWithOptions:…`, `URLByResolvingBookmarkData:…` | **[O]** Bookmarks survive renames/moves. |
| Thumbnails | `QuickLookThumbnailing`, `QuickLookUI` linked | **[O]** |
| Grid of items | `ESSCollectionView`, `ESSCollectionViewItem`, `ESSDroppedItem`, `ESSDroppedStackItem` | **[O]** NSCollectionView-based shelf. |
| Login item | `ESSModernLoginItemController`, `ServiceManagement` | **[I]** `SMAppService`. |
| Shortcuts | `AppIntents` + legacy `Intents` | **[O]** |
| UI stack | AppKit nibs + SwiftUI (widgets/clipboard) | **[O]** Hybrid. |

## 4. Behavior seen in the bundled demo media and in daily use

Sources: the onboarding videos (`0_dragstarts`, `1_atmouseloc`, `2_atedge`, ~3 s each) and
screenshots (`stacks`, `quicklook`, `settings`) shipped in `Resources/`, plus the owner's report
from daily use. Live UI exploration was not possible in this session (screen control was held
by another session).

- **[O, user]** The shelf stays hidden and only appears while something is being dragged.
- **[O, video]** "When a drag starts": a tall, narrow panel slides in at the left edge with a
  drop icon; the icon darkens when the file hovers it.
- **[O, video]** "At cursor position": a small square appears next to the pointer; after the
  drop it grows and settles at the screen edge.
- **[O, video]** "At the edge": nothing appears until the pointer reaches the screen edge.
- **[O, screenshot]** Hovering an item shows three small buttons on its right: remove,
  Quick Look (or split, for a stack) and lock/pin.
- **[O, screenshot]** During a new drag, a non-empty shelf grows an extra drop zone.
- **[O, screenshot]** Footer: settings menu on the left, clear button on the right.
- **[O, screenshot]** The *toggle shortcut* (default F5): press twice to save the clipboard,
  long-press to restore removed files. (Not ⌘C, as first assumed from the strings.)
- **[O, screenshot]** Settings tabs: General, Behavior, Advanced, Force Touch, Extensions.

## 4b. Still unverified
- **[?]** Exact edge-trigger distance and delays.
- **[?]** Whether the hidden shelf can be revealed by hovering the edge (Ledge adds this as an option).

## 5. What Ledge does differently (design choices, not observations)
- Native **Liquid Glass** (macOS 26+ SwiftUI `glassEffect`) instead of a visual-effect view.
- **English first**, Portuguese (Brazil) included; language follows the OS or a manual choice.
- Open source, no license checks, no network access at all.
- Scope v0.1 to the core loop: detect drag → park → drag out.
- The shelf height follows its content instead of a fixed tall column.
- Extras: optional "copy twice with ⌘C", reveal at the screen edge, `ledge://` URLs.
