import AppKit
import UniformTypeIdentifiers

/// "Share › Ledge": hands what was shared to Ledge and closes.
/// Files are opened with Ledge (as Finder's Open With does), so Ledge gets access to them.
/// Links, text and data without a file go through a named pasteboard, then `ledge://share`.
@objc(LedgeShareViewController)
final class ShareViewController: NSViewController {
    static let pasteboardPrefix = "io.github.lucasruon.ledge.share."
    static let nameType = NSPasteboard.PasteboardType("io.github.lucasruon.ledge.name")

    private let label = NSTextField(labelWithString: NSLocalizedString("Adding to Ledge…", comment: ""))

    override func loadView() {
        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let stack = NSStackView(views: [icon, label])
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 32),
                                     icon.heightAnchor.constraint(equalToConstant: 32)])
        view = stack
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        Task { @MainActor in await self.share() }
    }

    private func share() async {
        let inputs = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = inputs.flatMap { $0.attachments ?? [] }
        var files: [URL] = []
        var items: [NSPasteboardItem] = []
        // Shared text arrives as the item's content text, not as an attachment.
        for input in inputs {
            guard let text = input.attributedContentText?.string,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            items.append(item)
        }
        var unreadable = 0
        for provider in providers {
            if let url = await Self.url(from: provider) {
                if url.isFileURL {
                    files.append(url)
                } else {
                    let item = NSPasteboardItem()
                    item.setString(url.absoluteString, forType: .URL)
                    item.setString(url.absoluteString, forType: .string)
                    items.append(item)
                }
            } else if let item = await Self.dataItem(from: provider) {
                items.append(item)
            } else if let text = await Self.text(from: provider) {
                let item = NSPasteboardItem()
                item.setString(text, forType: .string)
                items.append(item)
            } else {
                unreadable += 1
            }
        }

        guard let ledge = Self.containingApp() else { return finish(failed: true) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        var failed = false
        if !files.isEmpty {
            failed = (try? await NSWorkspace.shared.open(files, withApplicationAt: ledge, configuration: configuration)) == nil
        }
        if !items.isEmpty {
            let id = UUID()
            let pasteboard = NSPasteboard(name: .init(Self.pasteboardPrefix + id.uuidString))
            pasteboard.clearContents()
            if pasteboard.writeObjects(items), let command = URL(string: "ledge://share?id=\(id.uuidString)") {
                let opened = (try? await NSWorkspace.shared.open([command], withApplicationAt: ledge, configuration: configuration)) != nil
                if !opened { pasteboard.releaseGlobally() } // Ledge never got the command: free the data now
                failed = !opened || failed
            } else {
                pasteboard.releaseGlobally()
                failed = true
            }
        }
        if failed || (files.isEmpty && items.isEmpty) {
            finish(failed: true)
        } else if unreadable > 0 {
            // The rest went through; say that some of it did not.
            label.stringValue = NSLocalizedString("Some items could not be added.", comment: "")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.finish(failed: false) }
        } else {
            finish(failed: false)
        }
    }

    private func finish(failed: Bool) {
        guard failed else {
            extensionContext?.completeRequest(returningItems: nil)
            return
        }
        label.stringValue = NSLocalizedString("Ledge could not take this.", comment: "")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
    }

    /// Ledge.app, three levels above Ledge.app/Contents/PlugIns/LedgeShare.appex.
    private static func containingApp() -> URL? {
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        if Bundle(url: app)?.bundleIdentifier == "io.github.lucasruon.ledge" { return app }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.github.lucasruon.ledge")
    }

    /// A file or a web link: what Finder and browsers share.
    private static func url(from provider: NSItemProvider) async -> URL? {
        guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                || provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
              provider.canLoadObject(ofClass: NSURL.self) else { return nil }
        return await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                continuation.resume(returning: (object as? NSURL) as URL?)
            }
        }
    }

    /// Plain text, or styled text (RTF, HTML) reduced to its words.
    private static func text(from provider: NSItemProvider) async -> String? {
        if provider.canLoadObject(ofClass: NSString.self) {
            return await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    continuation.resume(returning: (object as? NSString) as String?)
                }
            }
        }
        let styled = provider.registeredTypeIdentifiers.compactMap(UTType.init)
            .first { $0.conforms(to: .rtf) || $0.conforms(to: .flatRTFD) || $0.conforms(to: .html) }
        guard let styled else { return nil }
        let data: Data? = await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: styled) { data, _ in continuation.resume(returning: data) }
        }
        guard let data else { return nil }
        return (try? NSAttributedString(data: data, options: [:], documentAttributes: nil))?.string
    }

    /// Images, PDFs and other data shared without a file, kept in their own format.
    private static func dataItem(from provider: NSItemProvider) async -> NSPasteboardItem? {
        // Only concrete formats (PNG, JPEG, PDF, vCard…); "public.image" alone is an archived NSImage.
        let types = provider.registeredTypeIdentifiers.compactMap(UTType.init).filter { $0.preferredFilenameExtension != nil }
        let item = NSPasteboardItem()
        // Images and PDFs first, then any other data; if one representation fails, try the next.
        let candidates = types.filter { $0.conforms(to: .image) || $0.conforms(to: .pdf) }
            + types.filter { $0.conforms(to: .data) && !$0.conforms(to: .text) && !$0.conforms(to: .image) && !$0.conforms(to: .pdf) }
        var loaded: (Data, UTType)?
        for type in candidates {
            let data: Data? = await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(for: type) { data, _ in continuation.resume(returning: data) }
            }
            if let data, !data.isEmpty { loaded = (data, type); break }
        }
        if let (data, type) = loaded {
            item.setData(data, forType: .init(type.identifier))
        } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            // An in-memory image: NSImage, archived. Unarchive it and keep it as TIFF (Ledge stores PNG).
            let archive: Data? = await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(for: .image) { data, _ in continuation.resume(returning: data) }
            }
            guard let archive,
                  let image = (try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSImage.self, from: archive))
                    ?? NSImage(data: archive),
                  let tiff = image.tiffRepresentation else { return nil }
            item.setData(tiff, forType: .tiff)
        } else {
            return nil
        }
        if let name = provider.suggestedName, !name.isEmpty {
            item.setString(Self.baseName(name), forType: nameType)
        }
        return item
    }

    /// "Photo.jpeg" → "Photo", but "Report v1.2" stays whole: only a known file extension is dropped.
    static func baseName(_ name: String) -> String {
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty, UTType(filenameExtension: ext)?.isDynamic == false else { return name }
        return (name as NSString).deletingPathExtension
    }
}
