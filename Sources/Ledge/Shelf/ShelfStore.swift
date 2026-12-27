import AppKit
import Combine
import UniformTypeIdentifiers

/// Items on the shelf, saved between launches.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    @Published var selection: Set<UUID> = []
    /// The last batch taken off the shelf, newest first, for "Restore".
    @Published private(set) var lastRemoved: [ShelfItem] = []

    private let fileURL: URL
    /// Holds data that arrived without a file (images, file promises), so it can be dragged out later.
    let inbox: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ledge", isDirectory: true)
        inbox = base.appendingPathComponent("Inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("shelf.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([ShelfItem].self, from: data) {
            items = saved
        }
    }

    var isEmpty: Bool { items.isEmpty }
    var selectedItems: [ShelfItem] { items.filter { selection.contains($0.id) } }

    // MARK: Adding

    /// Adds files. With `stack`, several files become one item that is dragged out together.
    @discardableResult
    func add(files urls: [URL], stack: Bool, resolveAliases: Bool = true) -> [ShelfItem] {
        let refs = urls.compactMap { url -> FileRef? in
            var target = url.resolvingSymlinksInPath()
            if resolveAliases, (try? target.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true,
               let original = try? URL(resolvingAliasFileAt: target, options: [.withoutUI]) {
                target = original
            }
            return FileRef(url: target)
        }
        guard !refs.isEmpty else { return [] }
        let new: [ShelfItem] = stack && refs.count > 1
            ? [ShelfItem(content: .files(refs))]
            : refs.map { ShelfItem(content: .files([$0])) }
        insert(new)
        return new
    }

    @discardableResult
    func add(text: String) -> ShelfItem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let item: ShelfItem
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
           ["http", "https"].contains(scheme), !trimmed.contains(where: \.isWhitespace) {
            item = ShelfItem(content: .link(trimmed))
        } else {
            item = ShelfItem(content: .text(text))
        }
        insert([item])
        return item
    }

    @discardableResult
    func add(link url: URL) -> ShelfItem {
        let item = ShelfItem(content: .link(url.absoluteString))
        insert([item])
        return item
    }

    /// Saves raw data (for example a dragged image) into the inbox and adds it as a file.
    @discardableResult
    func add(data: Data, type: UTType, suggestedName: String?) -> ShelfItem? {
        guard let url = save(data: data, type: type, suggestedName: suggestedName) else { return nil }
        return add(files: [url], stack: false).first
    }

    /// Writes data into the inbox without adding it, so several can be added together (as a stack).
    func save(data: Data, type: UTType, suggestedName: String?) -> URL? {
        let ext = type.preferredFilenameExtension ?? "data"
        let base = (suggestedName?.isEmpty == false ? suggestedName! : String(localized: "Dropped item"))
        let url = uniqueInboxURL(name: base, ext: ext)
        return (try? data.write(to: url)) != nil ? url : nil
    }

    /// Files in temporary folders are copied into the inbox so they outlive their source.
    func keepingCopyIfTemporary(_ url: URL) -> URL {
        let source = url.resolvingSymlinksInPath() // copy the file itself, never a link to it
        // resolvingSymlinksInPath drops "/private", so /private/tmp/x comes back as /tmp/x: check both forms.
        let temporary = [FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path,
                         "/private/var/folders/", "/var/folders/", "/private/tmp/", "/tmp/"]
        guard temporary.contains(where: { source.path.hasPrefix($0) }) else { return url }
        let copy = uniqueInboxURL(name: url.deletingPathExtension().lastPathComponent, ext: url.pathExtension)
        return (try? FileManager.default.copyItem(at: source, to: copy)) != nil ? copy : url
    }

    func uniqueInboxURL(name: String, ext: String) -> URL {
        let clean = name.replacingOccurrences(of: "/", with: "-")
        var url = inbox.appendingPathComponent(clean).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = inbox.appendingPathComponent("\(clean) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return url
    }

    private func insert(_ new: [ShelfItem]) {
        items.insert(contentsOf: new, at: 0)
        save()
    }

    // MARK: Editing

    func togglePin(_ ids: Set<UUID>) {
        let pin = items.contains { ids.contains($0.id) && !$0.pinned }
        for i in items.indices where ids.contains(items[i].id) { items[i].pinned = pin }
        save()
    }

    /// Splits a stack into one item per file, in place.
    func split(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), case .files(let refs) = items[i].content,
              refs.count > 1 else { return }
        let parts = refs.map { ShelfItem(content: .files([$0]), pinned: items[i].pinned) }
        items.replaceSubrange(i...i, with: parts)
        selection = Set(parts.map(\.id))
        save()
    }

    /// Merges file items into one stack at the position of the first one.
    func merge(_ ids: Set<UUID>) {
        let chosen = items.filter { ids.contains($0.id) }
        let refs = chosen.flatMap { item -> [FileRef] in
            if case .files(let r) = item.content { return r }
            return []
        }
        guard refs.count > 1, let first = items.firstIndex(where: { ids.contains($0.id) }) else { return }
        let stack = ShelfItem(content: .files(refs), pinned: chosen.contains(where: \.pinned))
        let mergedIDs = Set(chosen.filter { if case .files = $0.content { true } else { false } }.map(\.id))
        items.removeAll { mergedIDs.contains($0.id) }
        items.insert(stack, at: min(first, items.count))
        selection = [stack.id]
        save()
    }

    /// Removes items. `includingPinned` is false for bulk actions so pinned items stay.
    func remove(_ ids: Set<UUID>, includingPinned: Bool = true) {
        let removed = items.filter { ids.contains($0.id) && (includingPinned || !$0.pinned) }
        guard !removed.isEmpty else { return }
        let gone = Set(removed.map(\.id))
        items.removeAll { gone.contains($0.id) }
        selection.subtract(gone)
        lastRemoved = removed
        save()
    }

    func removeAll(includingPinned: Bool = false) {
        remove(Set(items.map(\.id)), includingPinned: includingPinned)
    }

    func restoreLastRemoved() {
        guard !lastRemoved.isEmpty else { return }
        let existing = Set(items.map(\.id))
        let back = lastRemoved.filter { !existing.contains($0.id) }
        items.insert(contentsOf: back, at: 0)
        selection = Set(back.map(\.id))
        lastRemoved = []
        save()
    }

    func move(_ id: UUID, before target: UUID?) {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: from)
        let to = target.flatMap { t in items.firstIndex { $0.id == t } } ?? items.count
        items.insert(item, at: to)
        save()
    }

    /// Deletes inbox copies no item references anymore.
    func cleanInbox() {
        let used = Set(items.flatMap(\.fileURLs).map(\.standardizedFileURL.path))
            .union(lastRemoved.flatMap(\.fileURLs).map(\.standardizedFileURL.path))
        let files = (try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []
        // File promises live in a subfolder (Inbox/<UUID>/file): keep the folder while any file in it is used.
        for file in files where !used.contains(where: {
            $0 == file.standardizedFileURL.path || $0.hasPrefix(file.standardizedFileURL.path + "/")
        }) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Re-resolves every bookmark so titles show files' current names after a rename or move.
    func refreshReferences() {
        for i in items.indices {
            guard case .files(var refs) = items[i].content else { continue }
            for j in refs.indices { _ = refs[j].resolve() }
            items[i].content = .files(refs)
        }
        save()
    }

    func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
