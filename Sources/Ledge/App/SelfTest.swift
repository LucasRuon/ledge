import AppKit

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

        // Language
        check(AppLanguage.system.resolve(["pt-BR"]) == .portuguese, "Portuguese macOS resolves to Portuguese")
        check(AppLanguage.system.resolve(["pt-PT"]) == .portuguese, "European Portuguese falls back to Portuguese (Brazil)")
        check(AppLanguage.system.resolve(["de", "fr"]) == .english, "unsupported languages fall back to English")

        checkTranslations()

        print(failures == 0 ? "All checks passed" : "\(failures) check(s) failed")
        return failures == 0 ? 0 : 1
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
        for table in ["Localizable", "InfoPlist", "ServicesMenu"] {
            let en = keys("en", table), pt = keys("pt-BR", table)
            check(!en.isEmpty && en == pt, "\(table).strings has the same keys in English and Portuguese")
            if en != pt {
                print("  missing in pt-BR: \(en.subtracting(pt).sorted())")
                print("  missing in en: \(pt.subtracting(en).sorted())")
            }
        }
    }
}
