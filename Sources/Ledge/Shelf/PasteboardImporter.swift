import AppKit
import UniformTypeIdentifiers

/// Turns whatever is on a pasteboard (a drop, the clipboard, a Services request) into shelf items.
@MainActor
enum PasteboardImporter {
    static let readableTypes: [NSPasteboard.PasteboardType] =
        [.fileURL, .URL, .string, .png, .tiff, .pdf] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }

    static func canRead(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: readableTypes) != nil
    }

    /// Returns true when something was (or will be, for file promises) added.
    @discardableResult
    static func read(_ pasteboard: NSPasteboard, into store: ShelfStore, stack: Bool) -> Bool {
        // 1. Real files, kept by reference.
        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL], !urls.isEmpty {
            return !store.add(files: urls, stack: stack, resolveAliases: Preferences.shared.resolveAliases).isEmpty
        }

        // 2. Files that only exist once written (Photos, Mail attachments, some browsers).
        if let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
           !promises.isEmpty {
            receive(promises, into: store, stack: stack)
            return true
        }

        // Styled text from editors also carries a PDF or image rendering; it is still text.
        if pasteboard.availableType(from: [.rtf, .rtfd]) != nil, let text = pasteboard.string(forType: .string) {
            return store.add(text: text) != nil
        }

        // 3. Image or PDF data without a file.
        for (type, uti) in [(NSPasteboard.PasteboardType.png, UTType.png), (.tiff, .tiff), (.pdf, .pdf)] {
            guard let data = pasteboard.data(forType: type) else { continue }
            // TIFF is what most apps put on the pasteboard; PNG is smaller and opens everywhere.
            if uti == .tiff, let png = pngData(fromTIFF: data) {
                return store.add(data: png, type: .png, suggestedName: String(localized: "Image")) != nil
            }
            return store.add(data: data, type: uti, suggestedName: String(localized: "Image")) != nil
        }

        // 4. Web links, then plain text.
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], let url = urls.first,
           url.scheme?.hasPrefix("http") == true {
            store.add(link: url)
            return true
        }
        if let text = pasteboard.string(forType: .string) {
            return store.add(text: text) != nil
        }
        return false
    }

    /// PNG for a single image, even with several resolutions (1x and 2x of the same size in points);
    /// nil for real pages, which stay TIFF so none is lost. (Pages with the same size in points but
    /// different pixel sizes look exactly like resolutions of one image; those become one PNG.)
    static func pngData(fromTIFF data: Data) -> Data? {
        let reps = NSBitmapImageRep.imageReps(with: data).compactMap { $0 as? NSBitmapImageRep }
        guard let first = reps.first else { return nil }
        let pixelSizes = Set(reps.map { "\($0.pixelsWide)x\($0.pixelsHigh)" })
        let resolutionsOfOne = reps.allSatisfy { $0.size == first.size } && pixelSizes.count == reps.count
        guard reps.count == 1 || resolutionsOfOne,
              let largest = reps.max(by: { $0.pixelsWide < $1.pixelsWide }) else { return nil }
        return largest.representation(using: .png, properties: [:])
    }

    private static let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private static func receive(_ promises: [NSFilePromiseReceiver], into store: ShelfStore, stack: Bool) {
        let folder = store.inbox.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let batch = PromiseBatch(count: promises.count) { urls in store.add(files: urls, stack: stack) }
        for (index, promise) in promises.enumerated() {
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: promiseQueue) { url, error in
                let file = error == nil ? url : nil
                DispatchQueue.main.async { MainActor.assumeIsolated { batch.received(file, from: index) } }
            }
        }
    }
}

/// Collects the files of several promises into one addition. AppKit does not guarantee how many files each
/// promise delivers (`fileNames` can be empty before receiving), so the batch closes once every promise has
/// answered at least once; anything later is added on its own instead of crashing or stalling the batch.
@MainActor
final class PromiseBatch {
    private var waiting: Set<Int>
    private var files: [URL] = []
    private let add: ([URL]) -> Void

    init(count: Int, add: @escaping ([URL]) -> Void) {
        waiting = Set(0..<count)
        self.add = add
    }

    func received(_ file: URL?, from index: Int) {
        let closed = waiting.isEmpty
        waiting.remove(index)
        if closed {
            if let file { add([file]) }
            return
        }
        if let file { files.append(file) }
        if waiting.isEmpty, !files.isEmpty { add(files.sorted { $0.lastPathComponent < $1.lastPathComponent }) }
    }
}
