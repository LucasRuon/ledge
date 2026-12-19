import AppKit
import UniformTypeIdentifiers

/// What the Share extension hands over without a file: one pasteboard item per shared thing.
/// Files go another way (opened with Ledge), so macOS grants access to them as for Open With.
/// Keep the names in sync with Sources/LedgeShare/ShareViewController.swift.
@MainActor
enum SharePasteboard {
    /// One pasteboard per share, so two quick shares never overwrite each other.
    static func name(for id: UUID) -> NSPasteboard.Name {
        NSPasteboard.Name("io.github.lucasruon.ledge.share." + id.uuidString)
    }
    /// Suggested file name for data items.
    static let nameType = NSPasteboard.PasteboardType("io.github.lucasruon.ledge.name")

    /// Adds each item: a web link, raw data of any type (images, PDFs, contacts…) or text.
    @discardableResult
    static func read(_ pasteboard: NSPasteboard, into store: ShelfStore) -> Bool {
        var added = false
        for item in pasteboard.pasteboardItems ?? [] {
            if let string = item.string(forType: .URL), let url = URL(string: string), url.isWebLink {
                store.add(link: url)
                added = true
                continue
            }
            let suggested = item.string(forType: nameType)
            let dataType = item.types.lazy
                .filter { $0 != nameType && $0 != .string && $0 != .URL }
                .compactMap { UTType($0.rawValue) }
                // SVG is XML (text) but still an image file.
                .first { $0.conforms(to: .data) && (!$0.conforms(to: .text) || $0.conforms(to: .image)) }
            if let dataType, let data = item.data(forType: .init(dataType.identifier)), !data.isEmpty {
                let name = suggested ?? (dataType.conforms(to: .image) ? String(localized: "Image") : nil)
                // TIFF is how apps hold images in memory; PNG is smaller and opens everywhere.
                if dataType == .tiff, let png = PasteboardImporter.pngData(fromTIFF: data) {
                    added = store.add(data: png, type: .png, suggestedName: name) != nil || added
                } else {
                    added = store.add(data: data, type: dataType, suggestedName: name) != nil || added
                }
                continue
            }
            if let text = item.string(forType: .string) {
                added = store.add(text: text) != nil || added
            }
        }
        return added
    }
}
