import AppIntents
import AppKit
import UniformTypeIdentifiers

// Actions for the Shortcuts app, Spotlight and Siri. Every user-facing literal in this file is a
// Localizable.strings key (scripts/l10n.py collects them); phrases live in LedgeShortcuts.swift.

/// The running shelf, once the app finished starting up.
@MainActor
enum IntentBridge {
    static var shelf: ShelfController?

    /// Shortcuts may launch Ledge to run an action: wait for it to start (up to 5 s).
    static func ready() async throws -> ShelfController {
        for _ in 0..<50 {
            if let shelf { return shelf }
            try await Task.sleep(for: .milliseconds(100))
        }
        if let shelf { return shelf }
        throw LedgeIntentError.notReady
    }
}

enum LedgeIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notReady, nothingAdded, unsupportedLink

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "Ledge is still starting. Try again in a moment."
        case .nothingAdded: "Nothing that Ledge can hold was given."
        case .unsupportedLink: "Only web links (http or https) can be added as links."
        }
    }
}

struct AddFilesIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Files to Ledge"
    static let description = IntentDescription("Puts files on the shelf. Several files become a stack when stacking is on.")

    @Parameter(title: "Files", supportedContentTypes: [.item])
    var files: [IntentFile]

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$files) to Ledge")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let shelf = try await IntentBridge.ready()
        var urls: [URL] = []
        for file in files {
            if let url = file.fileURL, FileManager.default.fileExists(atPath: url.path) {
                // Shortcuts hands over temporary copies; keep them in the inbox so they outlive the run.
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                urls.append(shelf.store.keepingCopyIfTemporary(url))
            } else {
                let name = file.filename as NSString
                let known = UTType(filenameExtension: name.pathExtension).flatMap { $0.isDynamic ? nil : $0 }
                let type = file.type ?? known ?? .data
                // "Report v1.2" keeps its ".2"; only a real file extension is dropped.
                let base = known != nil ? name.deletingPathExtension : file.filename
                if let saved = shelf.store.save(data: file.data, type: type, suggestedName: base) {
                    urls.append(saved)
                }
            }
        }
        // All together, so several files become one stack when stacking is on.
        let added = !urls.isEmpty && !shelf.store.add(files: urls, stack: shelf.prefs.stackFiles,
                                                      resolveAliases: shelf.prefs.resolveAliases).isEmpty
        guard added else { throw LedgeIntentError.nothingAdded }
        shelf.show()
        return .result()
    }
}

struct AddTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Text to Ledge"
    static let description = IntentDescription("Puts a piece of text on the shelf. A web address becomes a link.")

    @Parameter(title: "Text", inputOptions: String.IntentInputOptions(multiline: true))
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to Ledge")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let shelf = try await IntentBridge.ready()
        guard shelf.store.add(text: text) != nil else { throw LedgeIntentError.nothingAdded }
        shelf.show()
        return .result()
    }
}

struct AddLinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Link to Ledge"
    static let description = IntentDescription("Puts a web link on the shelf.")

    @Parameter(title: "Link")
    var link: URL

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$link) to Ledge")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let shelf = try await IntentBridge.ready()
        guard link.isWebLink else {
            throw LedgeIntentError.unsupportedLink
        }
        shelf.store.add(link: link)
        shelf.show()
        return .result()
    }
}

struct AddClipboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Clipboard to Ledge"
    static let description = IntentDescription("Puts whatever is on the clipboard on the shelf.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let shelf = try await IntentBridge.ready()
        guard PasteboardImporter.canRead(.general) else { throw LedgeIntentError.nothingAdded }
        shelf.addFromClipboard()
        return .result()
    }
}

struct ShowShelfIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Ledge"
    static let description = IntentDescription("Shows the shelf, even when it is empty.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentBridge.ready().show()
        return .result()
    }
}

struct HideShelfIntent: AppIntent {
    static let title: LocalizedStringResource = "Hide Ledge"
    static let description = IntentDescription("Hides the shelf. Its items stay on it.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentBridge.ready().hide()
        return .result()
    }
}

struct RestoreRemovedIntent: AppIntent {
    static let title: LocalizedStringResource = "Restore Removed Items"
    static let description = IntentDescription("Puts the items removed last back on the shelf.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let shelf = try await IntentBridge.ready()
        shelf.store.restoreLastRemoved()
        shelf.show()
        return .result()
    }
}

struct ClearShelfIntent: AppIntent {
    static let title: LocalizedStringResource = "Clear Ledge"
    static let description = IntentDescription("Removes the items from the shelf. Files stay where they are; Restore Removed Items brings them back.")

    @Parameter(title: "Include pinned items", default: false)
    var includePinned: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Clear Ledge") {
            \.$includePinned
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let shelf = try await IntentBridge.ready()
        shelf.store.removeAll(includingPinned: includePinned)
        return .result()
    }
}

struct GetFilesIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Files from Ledge"
    static let description = IntentDescription("Returns the files on the shelf, newest first. Stacks give all their files.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let shelf = try await IntentBridge.ready()
        let files = IntentBridge.fileURLs(of: shelf.store.items).map {
            IntentFile(fileURL: $0, filename: $0.lastPathComponent, type: UTType(filenameExtension: $0.pathExtension))
        }
        return .result(value: files)
    }
}

extension IntentBridge {
    /// Files that still exist, in shelf order, stacks expanded.
    static func fileURLs(of items: [ShelfItem]) -> [URL] {
        items.flatMap(\.fileURLs).filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}
