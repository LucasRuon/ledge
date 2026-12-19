import AppKit

/// `ledge://` commands, for the Shortcuts app ("Open URL"), scripts and launchers.
///
///     ledge://show            ledge://hide            ledge://toggle
///     ledge://add?text=…      ledge://add?url=…       ledge://add?path=/a&path=/b
///     ledge://clipboard       ledge://restore         ledge://clear
///     ledge://share?id=UUID   (items the Share extension left on that share's pasteboard)
enum URLCommand: Equatable {
    case show, hide, toggle, clipboard, restore, clear
    case share(UUID)
    case addText(String), addLink(URL), addFiles([URL])

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "ledge" else { return nil }
        let name = (url.host() ?? url.path).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func values(_ key: String) -> [String] { items.filter { $0.name == key }.compactMap(\.value) }
        switch name {
        case "show": self = .show
        case "hide": self = .hide
        case "toggle": self = .toggle
        case "clipboard": self = .clipboard
        case "restore": self = .restore
        case "clear": self = .clear
        case "share":
            guard let id = values("id").first.flatMap(UUID.init(uuidString:)) else { return nil }
            self = .share(id)
        case "add":
            if let link = values("url").first, let parsed = URL(string: link), parsed.scheme?.hasPrefix("http") == true {
                self = .addLink(parsed)
            } else if !values("path").isEmpty {
                // Only existing files; a path cannot point Ledge at anything else.
                let files = values("path").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
                    .filter { FileManager.default.fileExists(atPath: $0.path) }
                guard !files.isEmpty else { return nil }
                self = .addFiles(files)
            } else if let text = values("text").first, !text.isEmpty {
                self = .addText(text)
            } else {
                return nil
            }
        default: return nil
        }
    }

    @MainActor
    func run(shelf: ShelfController) {
        switch self {
        case .show: shelf.show()
        case .hide: shelf.hide()
        case .toggle: shelf.toggle()
        case .clipboard: shelf.addFromClipboard()
        case .restore: shelf.store.restoreLastRemoved()
        case .clear: shelf.store.removeAll(includingPinned: false)
        case .share(let id):
            let pasteboard = NSPasteboard(name: SharePasteboard.name(for: id))
            if SharePasteboard.read(pasteboard, into: shelf.store) { shelf.show() }
            pasteboard.releaseGlobally()
        case .addText(let text): shelf.store.add(text: text); shelf.show()
        case .addLink(let url): shelf.store.add(link: url); shelf.show()
        case .addFiles(let urls):
            shelf.store.add(files: urls, stack: shelf.prefs.stackFiles, resolveAliases: shelf.prefs.resolveAliases)
            shelf.show()
        }
    }
}

extension URL {
    /// http or https: the only links Ledge keeps as links.
    var isWebLink: Bool { ["http", "https"].contains(scheme?.lowercased() ?? "") }
}

/// Lets the menu bar icon take drops. Clicks pass through to the status item button.
final class StatusDropView: NSView {
    private let onDrop: (NSPasteboard) -> Bool

    init(frame: NSRect, onDrop: @escaping (NSPasteboard) -> Bool) {
        self.onDrop = onDrop
        super.init(frame: frame)
        registerForDraggedTypes(PasteboardImporter.readableTypes)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Invisible to clicks (the button opens its menu) but visible to drag hit-testing.
    override func hitTest(_ point: NSPoint) -> NSView? {
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp: nil
        default: super.hitTest(point)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        (superview as? NSButton)?.highlight(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        (superview as? NSButton)?.highlight(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        (superview as? NSButton)?.highlight(false)
        return MainActor.assumeIsolated { onDrop(sender.draggingPasteboard) }
    }
}
