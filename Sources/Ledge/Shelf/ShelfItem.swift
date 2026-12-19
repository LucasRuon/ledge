import AppKit
import UniformTypeIdentifiers

/// A file held by reference. The bookmark follows renames and moves; `path` is the last known location.
struct FileRef: Codable, Hashable {
    var bookmark: Data
    var path: String

    init?(url: URL) {
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return nil
        }
        bookmark = data
        path = url.path
    }

    /// Current location, refreshing the bookmark when macOS reports it stale.
    mutating func resolve() -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else {
            return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        if stale, let fresh = FileRef(url: url) { self = fresh }
        path = url.path
        return url
    }

    var url: URL? {
        var copy = self
        return copy.resolve()
    }
}

struct ShelfItem: Codable, Identifiable, Hashable {
    enum Content: Codable, Hashable {
        /// One file, or a stack when there are several.
        case files([FileRef])
        case text(String)
        case link(String)
    }

    var id = UUID()
    var content: Content
    var added = Date()
    var pinned = false

    var isStack: Bool {
        if case .files(let refs) = content { return refs.count > 1 }
        return false
    }

    var fileURLs: [URL] {
        guard case .files(let refs) = content else { return [] }
        return refs.compactMap(\.url)
    }

    /// True when every referenced file is gone or sitting in the Trash.
    var isMissing: Bool {
        guard case .files = content else { return false }
        let urls = fileURLs
        return urls.isEmpty || urls.allSatisfy { $0.path.contains("/.Trash/") }
    }

    var title: String {
        switch content {
        case .files(let refs):
            if refs.count > 1 {
                return String(format: String(localized: "%lld items"), refs.count)
            }
            return refs.first.map { ($0.url?.lastPathComponent ?? ($0.path as NSString).lastPathComponent) } ?? ""
        case .text(let text):
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
        case .link(let link):
            return URL(string: link)?.host() ?? link
        }
    }

    /// Text placed on the pasteboard by Copy.
    var plainText: String {
        switch content {
        case .files: fileURLs.map(\.path).joined(separator: "\n")
        case .text(let text): text
        case .link(let link): link
        }
    }

    /// Writes this item to a pasteboard as native types so the receiving app picks what it understands.
    func pasteboardWriters() -> [NSPasteboardWriting] {
        switch content {
        case .files: fileURLs as [NSURL]
        case .text(let text): [text as NSString]
        case .link(let link):
            if let url = URL(string: link) { [url as NSURL] } else { [link as NSString] }
        }
    }

    /// What VoiceOver reads: the kind, the name or a short preview, then pinned / in the Trash.
    var accessibilityDescription: String {
        var parts: [String] = []
        switch content {
        case .files(let refs) where refs.count > 1:
            parts.append(String(format: String(localized: "Stack of %lld files"), refs.count))
            parts.append(refs.prefix(3).map { ($0.path as NSString).lastPathComponent }.joined(separator: ", "))
        case .files:
            parts.append(String(format: String(localized: "File %@"), title))
        case .text(let text):
            parts.append(String(format: String(localized: "Text: %@"), String(text.prefix(120))))
        case .link(let link):
            parts.append(String(format: String(localized: "Link: %@"), link))
        }
        if pinned { parts.append(String(localized: "pinned")) }
        if isMissing { parts.append(String(localized: "Moved to Trash")) }
        return parts.joined(separator: ", ")
    }
}
