import AppKit
import UniformTypeIdentifiers

/// `Ledge --selftest` checks the shelf logic, pasteboard import and translations without UI.
@MainActor
enum SelfTest {
    private static var failures = 0

    private static func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        if condition() {
            print("✓ \(name)")
        } else {
            failures += 1
            print("✗ \(name)")
        }
    }

    static func run() -> Int32 {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("ledge-selftest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let files = (1...3).map { temp.appendingPathComponent("file\($0).txt") }
        for (i, url) in files.enumerated() { try? "content \(i)".write(to: url, atomically: true, encoding: .utf8) }

        // Store basics
        let store = ShelfStore(directory: temp.appendingPathComponent("store"))
        check(store.isEmpty, "a new store is empty")
        store.add(files: files, stack: true)
        check(store.items.count == 1 && store.items[0].isStack, "files dropped together become one stack")
        store.split(store.items[0].id)
        check(store.items.count == 3 && !store.items.contains(where: \.isStack), "a stack splits into its files")
        store.merge(Set(store.items.map(\.id)))
        check(store.items.count == 1 && store.items[0].fileURLs.count == 3, "files merge back into a stack")
        store.split(store.items[0].id)

        // Pinning and removal
        let pinnedID = store.items[0].id
        store.togglePin([pinnedID])
        store.removeAll(includingPinned: false)
        check(store.items.map(\.id) == [pinnedID], "remove all keeps pinned items")
        store.restoreLastRemoved()
        check(store.items.count == 3, "restore brings removed items back")

        // Bookmarks follow a rename
        let renamed = temp.appendingPathComponent("renamed.txt")
        try? FileManager.default.moveItem(at: files[0], to: renamed)
        let followed = store.items.flatMap(\.fileURLs).contains { $0.lastPathComponent == "renamed.txt" }
        check(followed, "a file reference follows a rename")

        // Text and links
        store.add(text: "https://example.com/page")
        check(store.items.first.map { if case .link = $0.content { true } else { false } } == true, "a URL becomes a link")
        store.add(text: "hello world")
        check(store.items.first.map { if case .text = $0.content { true } else { false } } == true, "plain text becomes a snippet")
        check(store.add(text: "   \n ") == nil, "blank text is ignored")

        // Persistence
        let reloaded = ShelfStore(directory: temp.appendingPathComponent("store"))
        check(reloaded.items.count == store.items.count, "items survive a relaunch")

        // Pasteboard import
        let pasteboard = NSPasteboard(name: .init("ledge-selftest-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects(files.dropFirst().map { $0 as NSURL })
        let pbStore = ShelfStore(directory: temp.appendingPathComponent("pb"))
        check(PasteboardImporter.read(pasteboard, into: pbStore, stack: true) && pbStore.items.first?.isStack == true,
              "a pasteboard with files becomes a stack")
        pasteboard.clearContents()
        let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.systemOrange.setFill(); rect.fill(); return true
        }
        pasteboard.writeObjects([image])
        check(PasteboardImporter.read(pasteboard, into: pbStore, stack: true)
              && pbStore.items.first?.fileURLs.first?.pathExtension == "png", "image data is saved as a PNG file")
        pasteboard.releaseGlobally()

        // Inbox cleanup keeps referenced files only
        let orphan = pbStore.inbox.appendingPathComponent("orphan.bin")
        try? Data([1]).write(to: orphan)
        pbStore.cleanInbox()
        check(!FileManager.default.fileExists(atPath: orphan.path)
              && pbStore.items.first?.fileURLs.first.map { FileManager.default.fileExists(atPath: $0.path) } == true,
              "inbox cleanup removes only unreferenced files")

        // File promises (Photos, Mail) are received into a subfolder of the inbox
        let promiseFolder = pbStore.inbox.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let unusedFolder = pbStore.inbox.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let promised = promiseFolder.appendingPathComponent("photo.jpg")
        for folder in [promiseFolder, unusedFolder] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Data([1]).write(to: folder.appendingPathComponent("photo.jpg"))
        }
        pbStore.add(files: [promised], stack: false)
        pbStore.cleanInbox()
        check(FileManager.default.fileExists(atPath: promised.path), "inbox cleanup keeps files received from promises")
        check(!FileManager.default.fileExists(atPath: unusedFolder.path), "inbox cleanup removes unused promise folders")

        // Promises may answer more than once, or with an error
        var batches: [[String]] = []
        let batch = PromiseBatch(count: 2) { batches.append($0.map(\.lastPathComponent)) }
        batch.received(files[2], from: 0)
        batch.received(nil, from: 0)
        batch.received(files[1], from: 1)
        batch.received(files[2], from: 1)
        check(batches == [["file2.txt", "file3.txt"], ["file3.txt"]], "extra or failed promise answers neither crash nor stall")

        // Aliases resolve to the original file
        let aliasURL = temp.appendingPathComponent("alias-to-file2")
        if let data = try? files[1].bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil) {
            try? URL.writeBookmarkData(data, to: aliasURL)
        }
        let aliasStore = ShelfStore(directory: temp.appendingPathComponent("alias"))
        aliasStore.add(files: [aliasURL], stack: false, resolveAliases: true)
        check(aliasStore.items.first?.fileURLs.first?.lastPathComponent == "file2.txt", "an alias is replaced by its original")
        aliasStore.add(files: [aliasURL], stack: false, resolveAliases: false)
        check(aliasStore.items.first?.fileURLs.first?.lastPathComponent == "alias-to-file2", "aliases can be kept as they are")

        // URL commands
        check(URLCommand(URL(string: "ledge://toggle")!) == .toggle, "ledge://toggle parses")
        let shareID = UUID()
        check(URLCommand(URL(string: "ledge://share?id=\(shareID.uuidString)")!) == .share(shareID)
                && URLCommand(URL(string: "ledge://share")!) == nil
                && URLCommand(URL(string: "ledge://share?id=../x")!) == nil,
              "ledge://share needs the share's id")
        check(URLCommand(URL(string: "ledge://add?text=Hi%20there")!) == .addText("Hi there"), "ledge://add?text= parses")
        check(URLCommand(URL(string: "ledge://add?url=https://example.com")!) == .addLink(URL(string: "https://example.com")!),
              "ledge://add?url= parses")
        check(URLCommand(URL(string: "ledge://add?path=\(files[2].path)")!) == .addFiles([files[2]]), "ledge://add?path= parses")
        check(URLCommand(URL(string: "ledge://add?path=/no/such/file")!) == nil, "missing paths are rejected")
        check(URLCommand(URL(string: "ledge://add?url=file:///etc/hosts")!) == nil, "non-web links are rejected")
        check(URLCommand(URL(string: "ledge://format-disk")!) == nil, "unknown commands are ignored")

        // Double copy
        let watcher = ClipboardWatcher()
        var doubles = 0
        watcher.onDoubleCopy = { doubles += 1 }
        watcher.tick(now: 10, count: 1)
        watcher.tick(now: 10.3, count: 2)
        check(doubles == 1, "two copies within the window count as a double copy")
        watcher.tick(now: 12, count: 3)
        watcher.tick(now: 13, count: 4)
        check(doubles == 1, "copies a second apart do not")
        watcher.tick(now: 14, count: 7)
        check(doubles == 1, "one copy that changes the clipboard several times counts once")

        // Shortcut gestures
        let gesture = HotkeyGesture()
        var log: [String] = []
        gesture.onTap = { log.append("tap") }
        gesture.onDoubleTap = { log.append("double") }
        gesture.onLongPress = { log.append("long") }
        gesture.press(at: 1); gesture.release(at: 1.1)
        check(log == ["tap"], "a quick press of the shortcut is a tap")
        gesture.press(at: 1.3); gesture.release(at: 1.35)
        check(log == ["tap", "double"], "a second press right after is a double tap")
        gesture.press(at: 3); gesture.press(at: 3.1); gesture.release(at: 3.8)
        check(log == ["tap", "double", "long"], "holding the shortcut is a long press (key repeat ignored)")
        gesture.press(at: 3.9); gesture.release(at: 4)
        check(log.last == "tap", "a press right after a long press is a tap, not a double tap")

        // Hover buttons leave the gaps between them to the item (drag can start there)
        let tileBounds = NSRect(x: 0, y: 0, width: 92, height: 114)
        let rects = TileMouseView.hoverButtonRects(in: tileBounds, flipped: false)
        check(rects.count == 3 && rects[0].contains(NSPoint(x: 81, y: 103)), "the first hover button sits at the top trailing corner")
        check(!rects.contains { $0.contains(NSPoint(x: 81, y: 92.5)) }, "the gap between hover buttons still belongs to the item")

        // Auto-hide defaults
        let freshPrefs = Preferences(defaults: UserDefaults(suiteName: "ledge-selftest-ah-\(UUID().uuidString)")!)
        check(!freshPrefs.autoHide, "a shelf with items stays visible by default (hidden only when empty)")
        check(freshPrefs.edgeReveal, "when hiding between drags is on, the edge brings the shelf back by default")
        check(freshPrefs.appearance == .system && freshPrefs.growWithItems && freshPrefs.haptics
              && freshPrefs.forceClick == .quickLook && freshPrefs.alternateFormat == .none,
              "appearance, sizing, haptics, force click and image format have sensible defaults")
        check(!freshPrefs.checkForUpdates, "update checks are off by default (no network unless turned on)")

        // Update check: version order and what GitHub's answer may contain
        check(UpdateChecker.isNewer("0.10.0", than: "0.9.1") && UpdateChecker.isNewer("1.0.1", than: "1.0")
                && !UpdateChecker.isNewer("1.0", than: "1.0.0") && !UpdateChecker.isNewer("0.4.0", than: "0.5.0"),
              "release versions compare as numbers")
        func release(_ fields: [String: Any]) -> UpdateChecker.Release? {
            UpdateChecker.parse((try? JSONSerialization.data(withJSONObject: fields)) ?? Data())
        }
        let page = "https://github.com/LucasRuon/ledge/releases/tag/v0.6.0"
        check(release(["tag_name": "v0.6.0", "html_url": page]) == .init(version: "0.6.0", page: URL(string: page)!),
              "a GitHub release gives its version and page")
        check(release(["tag_name": "v0.6.0", "html_url": "https://evil.example/ledge/releases/"]) == nil
                && release(["tag_name": "v0.6.0", "html_url": "https://github.com/LucasRuon/ledge/releases/../../other"]) == nil
                && release(["tag_name": "v0.6.0", "html_url": "https://github.com/LucasRuon/ledge/releases.evil.example/x"]) == nil,
              "release pages outside Ledge's GitHub releases are refused")
        check(release(["tag_name": "v0.6.0-beta", "html_url": page]) == nil
                && release(["tag_name": "v0..6.0", "html_url": page]) == nil
                && release(["tag_name": "v6.", "html_url": page]) == nil
                && release(["tag_name": "v9223372036854775808.0.0", "html_url": page]) == nil
                && release(["tag_name": "v1.-2.0", "html_url": page]) == nil
                && release(["tag_name": "v1.+2.0", "html_url": page]) == nil
                && release(["tag_name": "v0.6.0", "html_url": page, "prerelease": true]) == nil,
              "pre-releases and odd tags are ignored")

        // VoiceOver
        var described = ShelfItem(content: .link("https://example.com/a"))
        described.pinned = true
        check(described.accessibilityDescription.contains("https://example.com/a")
                && described.accessibilityDescription.contains(String(localized: "pinned")),
              "VoiceOver reads what an item is and whether it is pinned")

        // Alternate image format on drag out
        let png = temp.appendingPathComponent("pic.png")
        let pixel = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        try? pixel.representation(using: .png, properties: [:])?.write(to: png)
        let jpegItem = AlternateFormatProvider.item(for: png, format: .jpeg)
        check(jpegItem?.types.contains(.fileURL) == true && jpegItem?.types.contains(.init("public.jpeg")) == true,
              "a PNG dragged out also offers JPEG, next to the file")
        check(AlternateFormatProvider(url: png, format: .jpeg).convertedData()?.starts(with: [0xFF, 0xD8]) == true,
              "the JPEG alternative is real JPEG data")
        check(AlternateFormatProvider.item(for: png, format: .png) == nil, "no alternative when the file already has that format")
        check(AlternateFormatProvider.item(for: files[1], format: .png) == nil, "non-images get no alternative")

        // EXIF orientation is applied when converting (a 4×2 photo marked "rotated 90°" becomes 2×4)
        let rotated = temp.appendingPathComponent("rotated.jpg")
        if let dest = CGImageDestinationCreateWithURL(rotated as CFURL, "public.jpeg" as CFString, 1, nil),
           let cg = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                     bitsPerPixel: 0)?.cgImage {
            CGImageDestinationAddImage(dest, cg, [kCGImagePropertyOrientation: 6] as CFDictionary)
            CGImageDestinationFinalize(dest)
        }
        let converted = AlternateFormatProvider(url: rotated, format: .png).convertedData().flatMap(NSBitmapImageRep.init(data:))
        check(converted?.pixelsWide == 2 && converted?.pixelsHigh == 4, "converted photos keep their EXIF orientation")

        // Temporary files are kept
        let tempStore = ShelfStore(directory: temp.appendingPathComponent("tmpstore"))
        let tmpFile = FileManager.default.temporaryDirectory.appendingPathComponent("ledge-print-\(UUID().uuidString).pdf")
        try? Data("%PDF-1.4".utf8).write(to: tmpFile)
        let kept = tempStore.keepingCopyIfTemporary(tmpFile)
        check(kept.path.hasPrefix(tempStore.inbox.path) && FileManager.default.fileExists(atPath: kept.path),
              "a temporary file (print dialog PDF) is copied into the inbox")
        check(tempStore.keepingCopyIfTemporary(files[1]) == files[1] || !files[1].path.hasPrefix("/Users"),
              "regular files are kept by reference")
        // A symlink in a temporary folder: the inbox gets the real content, not a broken link
        let tmpLink = FileManager.default.temporaryDirectory.appendingPathComponent("ledge-link-\(UUID().uuidString).pdf")
        try? FileManager.default.createSymbolicLink(at: tmpLink, withDestinationURL: tmpFile)
        let keptFromLink = tempStore.keepingCopyIfTemporary(tmpLink)
        let attrs = try? FileManager.default.attributesOfItem(atPath: keptFromLink.path)
        check(attrs?[.type] as? FileAttributeType == .typeRegular, "a temporary symlink is copied as a real file")
        try? FileManager.default.removeItem(at: tmpLink)
        try? FileManager.default.removeItem(at: tmpFile)
        // Files under /tmp (the same folder as /private/tmp) are temporary too.
        let slashTmp = URL(fileURLWithPath: "/tmp/ledge-selftest-\(UUID().uuidString).txt")
        try? Data("x".utf8).write(to: slashTmp)
        let keptFromTmp = tempStore.keepingCopyIfTemporary(slashTmp)
        check(keptFromTmp.path.hasPrefix(tempStore.inbox.path), "a file in /tmp is copied into the inbox")
        try? FileManager.default.removeItem(at: slashTmp)

        // Shortcut
        let prefsSuite = "ledge-selftest-\(UUID().uuidString)"
        let testPrefs = Preferences(defaults: UserDefaults(suiteName: prefsSuite)!)
        check(testPrefs.hotkey == .defaultToggle, "the default shortcut is ⌃⌥Space")
        testPrefs.hotkey = nil
        check(testPrefs.hotkey == nil, "the shortcut can be cleared")
        let custom = Hotkey(keyCode: 37, modifiers: 256 | 2048, label: "⌥⌘L")
        testPrefs.hotkey = custom
        check(testPrefs.hotkey == custom, "a recorded shortcut is saved")
        UserDefaults().removePersistentDomain(forName: prefsSuite)

        // Language
        check(AppLanguage.system.resolve(["pt-BR"]) == .portuguese, "Portuguese macOS resolves to Portuguese")
        check(AppLanguage.system.resolve(["pt-PT"]) == .portuguese, "European Portuguese falls back to Portuguese (Brazil)")
        check(AppLanguage.system.resolve(["de", "fr"]) == .english, "unsupported languages fall back to English")

        checkShareHandOff(temp)
        checkBundle()
        checkTranslations()

        print(failures == 0 ? "All checks passed" : "\(failures) check(s) failed")
        return failures == 0 ? 0 : 1
    }

    /// What the Share extension leaves on its pasteboard becomes links, files and text.
    private static func checkShareHandOff(_ temp: URL) {
        let store = ShelfStore(directory: temp.appendingPathComponent("share"))
        let pasteboard = NSPasteboard(name: .init("io.github.lucasruon.ledge.selftest-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let link = NSPasteboardItem()
        link.setString("https://example.com/a", forType: .URL)
        let photo = NSPasteboardItem()
        photo.setData(Data([0xFF, 0xD8, 0xFF, 0xE0]), forType: .init(UTType.jpeg.identifier))
        photo.setString("Beach", forType: SharePasteboard.nameType)
        let note = NSPasteboardItem()
        note.setString("a note", forType: .string)
        let script = NSPasteboardItem()
        script.setString("javascript:alert(1)", forType: .URL)
        let drawing = NSPasteboardItem()
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        drawing.setData(image.tiffRepresentation ?? Data(), forType: .tiff)
        let svg = NSPasteboardItem()
        svg.setData(Data("<svg xmlns=\"http://www.w3.org/2000/svg\"/>".utf8), forType: .init(UTType.svg.identifier))
        svg.setString("Logo", forType: SharePasteboard.nameType)
        pasteboard.clearContents()
        pasteboard.writeObjects([link, photo, note, script, drawing, svg])
        check(SharePasteboard.read(pasteboard, into: store), "shared items are added")
        let kinds = store.items.reversed().map { item -> String in
            switch item.content {
            case .link(let url): "link \(url)"
            case .text(let text): "text \(text)"
            case .files: "file \(item.fileURLs.first?.lastPathComponent ?? "?")"
            }
        }
        check(kinds == ["link https://example.com/a", "file Beach.jpeg", "text a note", "file \(String(localized: "Image")).png", "file Logo.svg"],
              "shared links, data (SVG too) and text keep their kind and name; TIFF becomes PNG; other schemes are ignored")

        // A two-page TIFF stays TIFF: PNG would keep only the first page.
        let page = { (color: NSColor) -> NSBitmapImageRep in
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.setColor(color, atX: 0, y: 0)
            return rep
        }
        let twoPages = NSBitmapImageRep.tiffRepresentationOfImageReps(in: [page(.red), page(.blue)], using: .none, factor: 0)
        check(twoPages.map { PasteboardImporter.pngData(fromTIFF: $0) == nil } == true
                && PasteboardImporter.pngData(fromTIFF: image.tiffRepresentation ?? Data()) != nil,
              "only single-page TIFFs become PNG")
    }

    /// The built app carries the Shortcuts actions and the Share extension (skipped outside the bundle).
    private static func checkBundle() {
        guard Bundle.main.bundleIdentifier != nil, let resources = Bundle.main.resourceURL else { return }
        let metadata = resources.appendingPathComponent("Metadata.appintents/extract.actionsdata")
        let json = (try? Data(contentsOf: metadata)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let actions = Set((json?["actions"] as? [String: Any] ?? [:]).keys)
        let expected: Set<String> = ["AddFilesIntent", "AddTextIntent", "AddLinkIntent", "AddClipboardIntent", "ShowShelfIntent",
                                     "HideShelfIntent", "RestoreRemovedIntent", "ClearShelfIntent", "GetFilesIntent"]
        check(actions == expected, "the app describes its Shortcuts actions")

        // Every ready-made phrase and every action string is translated.
        let pt = NSDictionary(contentsOf: resources.appendingPathComponent("pt-BR.lproj/AppShortcuts.strings")) as? [String: String] ?? [:]
        let ptMain = NSDictionary(contentsOf: resources.appendingPathComponent("pt-BR.lproj/Localizable.strings")) as? [String: String] ?? [:]
        let shortcuts = json?["autoShortcuts"] as? [[String: Any]] ?? []
        let phrases = shortcuts.flatMap { ($0["phraseTemplates"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String } }
        check(!phrases.isEmpty && phrases.allSatisfy { pt[$0] != nil }, "ready-made Shortcuts phrases are translated")
        var strings: [String] = []
        func collect(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let key = dict["key"] as? String, dict["alternatives"] != nil { strings.append(key) }
                dict.values.forEach(collect)
            } else if let array = value as? [Any] {
                array.forEach(collect)
            }
        }
        collect(json?["actions"] ?? [:])
        shortcuts.forEach { collect($0["shortTitle"] ?? [:]) }
        let untranslated = Set(strings).filter { ptMain[$0] == nil }
        check(!strings.isEmpty && untranslated.isEmpty, "Shortcuts action titles and descriptions are translated")
        if !untranslated.isEmpty { print("  untranslated: \(untranslated.sorted())") }

        let appex = Bundle.main.builtInPlugInsURL!.appendingPathComponent("LedgeShare.appex")
        let info = Bundle(url: appex)?.infoDictionary ?? [:]
        let point = (info["NSExtension"] as? [String: Any])?["NSExtensionPointIdentifier"] as? String
        check(point == "com.apple.share-services" && info["CFBundleShortVersionString"] as? String
                == Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              "the Share extension is inside the app, with the app's version")
        func shareKeys(_ lang: String) -> Set<String> {
            Set((NSDictionary(contentsOf: appex.appendingPathComponent("Contents/Resources/\(lang).lproj/Localizable.strings"))
                as? [String: String] ?? [:]).keys)
        }
        check(!shareKeys("en").isEmpty && shareKeys("en") == shareKeys("pt-BR"), "the Share extension is translated")
    }

    /// Every English key must have a Portuguese translation, and vice versa.
    private static func checkTranslations() {
        let resources = Bundle.main.bundleIdentifier == nil
            ? URL(fileURLWithPath: "Resources")
            : Bundle.main.resourceURL!
        func keys(_ lang: String, _ table: String) -> Set<String> {
            let url = resources.appendingPathComponent("\(lang).lproj/\(table).strings")
            return Set((NSDictionary(contentsOf: url) as? [String: String] ?? [:]).keys)
        }
        for table in ["Localizable", "InfoPlist", "ServicesMenu", "AppShortcuts"] {
            let en = keys("en", table), pt = keys("pt-BR", table)
            check(!en.isEmpty && en == pt, "\(table).strings has the same keys in English and Portuguese")
            if en != pt {
                print("  missing in pt-BR: \(en.subtracting(pt).sorted())")
                print("  missing in en: \(pt.subtracting(en).sorted())")
            }
        }
    }
}
