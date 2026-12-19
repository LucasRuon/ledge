import AppKit
import Combine
import Quartz
import SwiftUI

/// Owns the shelf panel: when it appears, where it sits, and what its items do.
@MainActor
final class ShelfController {
    let store: ShelfStore
    let prefs: Preferences
    private let state = ShelfUIState()
    private let panel = ShelfPanel()
    private let watcher = DragWatcher()
    private let quickLook = QuickLookSource()
    private var bag: Set<AnyCancellable> = []

    /// Shown by a drag (not by the user); such a shelf goes away again if nothing was dropped.
    private var shownByDrag = false
    /// The user hid a non-empty shelf; it comes back with the next drag or the shortcut.
    private var hiddenByUser = false
    private var draggingOut: [UUID] = []
    private var hideWork: DispatchWorkItem?
    private var autoHideWork: DispatchWorkItem?
    private var pointerIsInside = false
    /// Opened on purpose (shortcut, menu): stays until the pointer has visited it and left.
    private var openedByUser = false
    private var edgeMonitor: Any?
    /// Global monitors skip Ledge's own windows (Settings could sit at the edge), so a local one covers those.
    private var localEdgeMonitor: Any?
    private var lastEdgeReveal: TimeInterval = 0

    var onOpenSettings: (() -> Void)?
    var onAbout: (() -> Void)?

    init(store: ShelfStore, prefs: Preferences? = nil) {
        self.store = store
        self.prefs = prefs ?? .shared

        let content = NSHostingView(rootView: ShelfView(store: store, state: state, controller: self))
        content.sizingOptions = []
        let root = DropTargetView(content: content)
        root.controller = self
        panel.contentView = root
        panel.quickLookSource = quickLook
        panel.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        panel.onImport = { [weak self] pasteboard in self?.accept(pasteboard, showing: true) ?? false }

        watcher.onBegin = { [weak self] drag in self?.dragBegan(drag) }
        watcher.onMove = { [weak self] drag in self?.dragMoved(drag) }
        watcher.onEnd = { [weak self] _ in self?.dragEnded() }

        store.$items
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.itemsChanged() }
            .store(in: &bag)
        self.prefs.changed
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] in self?.preferencesChanged() }
            .store(in: &bag)
    }

    func start() {
        if prefs.appear != .shortcutOnly { watcher.start() }
        updateEdgeMonitor()
        if !store.isEmpty && !prefs.autoHide { show(animated: false) }
    }

    // MARK: Auto-hide

    /// Hides the shelf when nothing needs it: no drag, pointer elsewhere, no preview or drag-out in progress.
    private func scheduleAutoHide(after delay: TimeInterval = 0.8) {
        autoHideWork?.cancel()
        guard prefs.autoHide else { return } // visibility is checked when it fires
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.autoHideIfIdle() }
        }
        autoHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func autoHideIfIdle() {
        guard prefs.autoHide, panel.isVisible, !openedByUser, !pointerIsInside, !state.externalDrag,
              draggingOut.isEmpty, !NSMouseInRect(NSEvent.mouseLocation, panel.frame, false) else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible {
            scheduleAutoHide(after: 1) // check again once the preview closes
            return
        }
        hide()
    }

    func pointerInside(_ inside: Bool) {
        pointerIsInside = inside
        if inside {
            autoHideWork?.cancel()
        } else {
            openedByUser = false
            scheduleAutoHide()
        }
    }

    /// Touching the screen edge where the shelf lives brings it back when it holds something.
    private func updateEdgeMonitor() {
        // "Only with the keyboard shortcut" means nothing else brings the shelf up.
        let wanted = prefs.autoHide && prefs.edgeReveal && prefs.appear != .shortcutOnly
        if wanted, edgeMonitor == nil {
            edgeMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkEdge() }
            }
            localEdgeMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
                MainActor.assumeIsolated { self?.checkEdge() }
                return event
            }
        } else if !wanted {
            for monitor in [edgeMonitor, localEdgeMonitor].compactMap({ $0 }) { NSEvent.removeMonitor(monitor) }
            edgeMonitor = nil
            localEdgeMonitor = nil
        }
    }

    private func checkEdge() {
        guard !panel.isVisible, !store.isEmpty else { return }
        let point = NSEvent.mouseLocation
        guard let screen = screen(containing: point) else { return }
        let frame = screen.frame
        let atEdge = prefs.edge == .left ? point.x <= frame.minX + 1 : point.x >= frame.maxX - 2
        // Only along the shelf's own height, so the rest of the edge stays free (hot corners, Dock).
        let target = self.frame(near: nil)
        guard atEdge, point.y >= target.minY, point.y <= target.maxY else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastEdgeReveal > 0.4 else { return }
        lastEdgeReveal = now
        show()
        scheduleAutoHide(after: 1.5) // gone again if the pointer does not move onto it
    }

    var isVisible: Bool { panel.isVisible }

    // MARK: Drag detection

    private func shouldReact(to drag: DragWatcher.Drag) -> Bool {
        if let flag = prefs.skipKey.flag, drag.modifiers.contains(flag) { return false }
        if let app = drag.sourceApp, prefs.ignoredApps.contains(app) { return false }
        if let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, prefs.ignoredApps.contains(app) {
            return false
        }
        return true
    }

    private func dragBegan(_ drag: DragWatcher.Drag) {
        hideWork?.cancel()
        guard shouldReact(to: drag) else { return }
        setExternalDrag(true)
        switch prefs.appear {
        case .dragStart: showForDrag(near: nil)
        case .atPointer: showForDrag(near: drag.location)
        case .screenEdge, .shortcutOnly: break
        }
    }

    private func dragMoved(_ drag: DragWatcher.Drag) {
        guard prefs.appear == .screenEdge, !panel.isVisible || hiddenByUser, shouldReact(to: drag),
              let screen = screen(containing: drag.location) else { return }
        let frame = screen.frame
        let atEdge = prefs.edge == .left ? drag.location.x <= frame.minX + 3 : drag.location.x >= frame.maxX - 3
        if atEdge { showForDrag(near: nil) }
    }

    private func dragEnded() {
        setExternalDrag(false)
        scheduleAutoHide(after: 1.0)
        guard shownByDrag else { return }
        // Give the drop a moment to land before deciding.
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.shownByDrag else { return }
                self.shownByDrag = false
                if self.store.isEmpty { self.hide() }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// While something is being dragged, a non-empty shelf shows an extra drop zone on top.
    private func setExternalDrag(_ active: Bool) {
        guard state.externalDrag != active else { return }
        state.externalDrag = active
        if panel.isVisible { panel.setFrame(frame(near: nil, keepingOrigin: true), display: true, animate: true) }
    }

    func isHovered(_ id: UUID) -> Bool { state.hovered == id }

    func setHovered(_ id: UUID?) {
        if state.hovered != id { state.hovered = id }
    }

    /// Leaving item A must not clear item B when the pointer already entered B.
    func endHover(_ id: UUID) {
        if state.hovered == id { state.hovered = nil }
    }

    private func showForDrag(near point: NSPoint?) {
        if panel.isVisible && !hiddenByUser { return }
        shownByDrag = store.isEmpty || hiddenByUser
        show(near: point)
    }

    // MARK: Showing

    func toggle() {
        if panel.isVisible {
            hiddenByUser = !store.isEmpty
            hide()
        } else {
            hiddenByUser = false
            openedByUser = true
            show()
            panel.makeKey()
        }
    }

    func show(near point: NSPoint? = nil, animated: Bool = true) {
        hiddenByUser = false
        if !openedByUser { scheduleAutoHide(after: 2.5) }
        let target = frame(near: point)
        if panel.isVisible {
            panel.setFrame(target, display: true, animate: animated)
            return
        }
        let still = prefs.reduceMotion
        let slide: CGFloat = point == nil && !still ? (prefs.edge == .left ? -24 : 24) : 0
        panel.setFrame(target.offsetBy(dx: slide, dy: 0), display: false)
        panel.alphaValue = animated ? 0 : 1
        panel.orderFrontRegardless()
        guard animated else { panel.setFrame(target, display: true); return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = still ? 0.12 : 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
    }

    func hide() {
        hideWork?.cancel()
        autoHideWork?.cancel()
        shownByDrag = false
        openedByUser = false
        guard panel.isVisible else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().orderOut(nil) }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            panel.animator().alphaValue = 0
        }, completionHandler: { [panel] in
            MainActor.assumeIsolated {
                if panel.alphaValue == 0 { panel.orderOut(nil) }
            }
        })
    }

    private func itemsChanged() {
        if store.isEmpty {
            if !shownByDrag && draggingOut.isEmpty { hide() }
        } else if panel.isVisible {
            panel.setFrame(frame(near: nil, keepingOrigin: true), display: true, animate: true)
        } else if !hiddenByUser {
            show()
            scheduleAutoHide(after: 2.5)
        }
    }

    private func preferencesChanged() {
        if prefs.appear == .shortcutOnly { watcher.stop() } else { watcher.start() }
        updateEdgeMonitor()
        if !prefs.autoHide, !store.isEmpty, !panel.isVisible, !hiddenByUser { show() }
        if prefs.autoHide, panel.isVisible { scheduleAutoHide() }
        if panel.isVisible { panel.setFrame(frame(near: nil), display: true, animate: true) }
    }

    // MARK: Geometry

    private func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
    }

    /// Grows with the number of items (or stays sized for three), up to most of the screen.
    func contentSize(for screen: NSScreen) -> NSSize {
        let tile = prefs.size.tile
        let width = tile + 28
        let itemHeight = tile + 22 + 6
        let chrome: CGFloat = 8 * 2 + 6 * 2
        let footer: CGFloat = 34
        let dropZone: CGFloat = state.externalDrag && !store.isEmpty ? tile * 0.7 + 6 : 0
        let height: CGFloat
        if !prefs.growWithItems {
            height = 3 * itemHeight + footer + chrome + dropZone
        } else if store.isEmpty {
            height = tile + 40 + chrome
        } else {
            height = CGFloat(store.items.count) * itemHeight + footer + chrome + dropZone
        }
        return NSSize(width: width, height: min(height, screen.visibleFrame.height * 0.8))
    }

    private func frame(near point: NSPoint?, keepingOrigin: Bool = false) -> NSRect {
        let mouse = point ?? NSEvent.mouseLocation
        let screen = (keepingOrigin && panel.isVisible ? panel.screen : nil) ?? screen(containing: mouse) ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let size = contentSize(for: screen)
        var origin = NSPoint.zero

        if let point {
            // Next to the pointer, nudged inside the screen.
            origin = NSPoint(x: point.x + 28, y: point.y - size.height / 2)
            if origin.x + size.width > visible.maxX { origin.x = point.x - 28 - size.width }
        } else {
            origin.x = prefs.edge == .left ? visible.minX + 6 : visible.maxX - size.width - 6
            switch prefs.anchor {
            case .top: origin.y = visible.maxY - size.height - 6
            case .center: origin.y = visible.midY - size.height / 2
            case .bottom: origin.y = visible.minY + 6
            }
        }
        if keepingOrigin, panel.isVisible, point == nil, prefs.appear == .atPointer, store.isEmpty {
            // An empty shelf next to the pointer stays there; once it holds something it settles at the edge.
            origin.x = panel.frame.minX
            origin.y = panel.frame.maxY - size.height
        }
        origin.x = min(max(origin.x, visible.minX + 4), visible.maxX - size.width - 4)
        origin.y = min(max(origin.y, visible.minY + 4), visible.maxY - size.height - 4)
        return NSRect(origin: origin, size: size)
    }

    // MARK: Drops

    func setDropTargeted(_ targeted: Bool) {
        state.dropTargeted = targeted
    }

    /// `showing` brings the shelf up afterwards, for drops that land elsewhere (the menu bar icon).
    func accept(_ pasteboard: NSPasteboard, showing: Bool = false) -> Bool {
        let added = PasteboardImporter.read(pasteboard, into: store, stack: prefs.stackFiles)
        if added {
            shownByDrag = false
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            if showing { show() }
        }
        return added
    }

    func addFromClipboard() {
        if PasteboardImporter.read(.general, into: store, stack: prefs.stackFiles) {
            show()
        } else {
            NSSound.beep()
        }
    }

    // MARK: Item interaction

    func click(_ id: UUID, modifiers: NSEvent.ModifierFlags, count: Int) {
        if modifiers.contains(.command) {
            if store.selection.contains(id) { store.selection.remove(id) } else { store.selection.insert(id) }
        } else if modifiers.contains(.shift), let anchor = store.items.firstIndex(where: { store.selection.contains($0.id) }),
                  let target = store.items.firstIndex(where: { $0.id == id }) {
            store.selection = Set(store.items[min(anchor, target)...max(anchor, target)].map(\.id))
        } else if !store.selection.contains(id) {
            store.selection = [id]
        }
        if count == 2 { open([id]) }
        panel.makeKey()
    }

    /// A plain click on an item of a multiple selection, released without dragging, selects just that item.
    func clickEnded(_ id: UUID, modifiers: NSEvent.ModifierFlags) {
        guard modifiers.intersection([.command, .shift]).isEmpty, store.selection.count > 1,
              store.selection.contains(id) else { return }
        store.selection = [id]
    }

    func itemsForDrag(startingAt id: UUID) -> [ShelfItem] {
        let ids = store.selection.contains(id) ? store.selection : [id]
        if !store.selection.contains(id) { store.selection = [id] }
        return store.items.filter { ids.contains($0.id) && !$0.isMissing }
    }

    func dragImage(for item: ShelfItem) -> NSImage {
        switch item.content {
        case .files:
            if let url = item.fileURLs.first { return NSWorkspace.shared.icon(forFile: url.path) }
        case .text:
            return NSImage(systemSymbolName: "text.quote", accessibilityDescription: nil) ?? NSImage()
        case .link:
            return NSImage(systemSymbolName: "link", accessibilityDescription: nil) ?? NSImage()
        }
        return NSImage()
    }

    func quickLook(_ id: UUID) {
        store.selection = [id]
        quickLookSelection()
    }

    /// Firm press on an item, as chosen in Settings › Force Click.
    func forceClick(_ id: UUID) {
        guard let item = store.items.first(where: { $0.id == id }) else { return }
        switch prefs.forceClick {
        case .quickLook: item.isStack ? store.split(id) : quickLook(id)
        case .selectAll: store.selection = Set(store.items.map(\.id))
        case .revealInFinder: reveal([id])
        case .pin: store.togglePin([id])
        }
        if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
    }

    /// What a dragged item puts on the pasteboard, plus the alternate image format when one is chosen.
    func dragWriters(for item: ShelfItem) -> [NSPasteboardWriting] {
        guard case .files = item.content, prefs.alternateFormat != .none else { return item.pasteboardWriters() }
        return item.fileURLs.map { url -> NSPasteboardWriting in
            if let rich = AlternateFormatProvider.item(for: url, format: prefs.alternateFormat) { return rich }
            return url as NSURL
        }
    }

    func dragOutBegan(_ ids: [UUID]) {
        draggingOut = ids
    }

    func dragOutEnded(operation: NSDragOperation) {
        let ids = Set(draggingOut)
        draggingOut = []
        scheduleAutoHide()
        // Holding fn while dropping flips "remove after dragging out" for this drag.
        let remove = prefs.removeOnDragOut != NSEvent.modifierFlags.contains(.function)
        guard !operation.isEmpty, remove else { return }
        store.remove(ids, includingPinned: false)
    }

    private var selectedOrNone: Set<UUID> { store.selection }

    private func handleKey(_ event: NSEvent) -> Bool {
        let ids = store.selection
        let command = event.modifierFlags.contains(.command)
        switch (event.keyCode, command) {
        case (49, false): quickLookSelection(); return true                 // space
        case (51, _), (117, _): store.remove(ids); return true              // delete, forward delete
        case (36, false), (76, false): open(ids); return true              // return
        case (53, false): store.selection = []; hide(); return true        // escape
        case (0, true): store.selection = Set(store.items.map(\.id)); return true // ⌘A
        case (8, true): copy(ids); return true                              // ⌘C
        case (9, true): addFromClipboard(); return true                     // ⌘V
        case (6, true): store.restoreLastRemoved(); return true             // ⌘Z
        case (126, false), (125, false): moveSelection(by: event.keyCode == 126 ? -1 : 1); return true
        default: return false
        }
    }

    private func moveSelection(by delta: Int) {
        guard !store.items.isEmpty else { return }
        let current = store.items.firstIndex { store.selection.contains($0.id) } ?? (delta > 0 ? -1 : store.items.count)
        let next = min(max(current + delta, 0), store.items.count - 1)
        store.selection = [store.items[next].id]
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { quickLookSelection(reload: true) }
    }

    // MARK: Actions

    private func items(_ ids: Set<UUID>) -> [ShelfItem] { store.items.filter { ids.contains($0.id) } }

    func open(_ ids: Set<UUID>) {
        for item in items(ids) {
            switch item.content {
            case .files: item.fileURLs.forEach { NSWorkspace.shared.open($0) }
            case .link(let link): if let url = URL(string: link) { NSWorkspace.shared.open(url) }
            case .text: quickLook(urls: [textPreviewURL(for: item)])
            }
        }
    }

    func reveal(_ ids: Set<UUID>) {
        let urls = items(ids).flatMap(\.fileURLs)
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    func copy(_ ids: Set<UUID>) {
        let chosen = items(ids)
        guard !chosen.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(chosen.flatMap { $0.pasteboardWriters() })
    }

    func quickLookSelection(reload: Bool = false) {
        let chosen = items(store.selection)
        var urls = chosen.flatMap(\.fileURLs)
        urls += chosen.filter { if case .text = $0.content { true } else { false } }.map(textPreviewURL(for:))
        quickLook(urls: urls, reload: reload)
    }

    private func quickLook(urls: [URL], reload: Bool = false) {
        guard !urls.isEmpty else { return }
        quickLook.urls = urls
        panel.makeKey()
        let preview = QLPreviewPanel.shared()!
        if preview.isVisible && !reload {
            preview.orderOut(nil)
        } else {
            preview.updateController()
            preview.reloadData()
            preview.makeKeyAndOrderFront(nil)
        }
    }

    private func textPreviewURL(for item: ShelfItem) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Ledge-\(item.id.uuidString).txt")
        try? item.plainText.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Renames a file in place. The bookmark follows the new name.
    func rename(_ url: URL) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename")
        alert.informativeText = url.deletingLastPathComponent().path
        let field = NSTextField(string: url.lastPathComponent)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        // Select the name without the extension, like Finder.
        DispatchQueue.main.async {
            let stem = (url.lastPathComponent as NSString).deletingPathExtension
            field.currentEditor()?.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), name != url.lastPathComponent else { return }
        do {
            try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
            store.refreshReferences()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Moves or copies files into a chosen folder. Moved items stay on the shelf at their new place.
    func transfer(_ urls: [URL], move: Bool) {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = move ? String(localized: "Move") : String(localized: "Copy")
        panel.message = move ? String(localized: "Choose where to move the files.") : String(localized: "Choose where to copy the files.")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        for url in urls {
            let target = folder.appendingPathComponent(url.lastPathComponent)
            do {
                if move { try FileManager.default.moveItem(at: url, to: target) }
                else { try FileManager.default.copyItem(at: url, to: target) }
            } catch {
                NSAlert(error: error).runModal()
                break
            }
        }
        if move { store.refreshReferences() }
    }

    func removeAllFromFooter() {
        store.removeAll(includingPinned: false)
    }

    // MARK: Menus

    func showItemMenu(for id: UUID, event: NSEvent, in view: NSView) {
        if !store.selection.contains(id) { store.selection = [id] }
        let ids = store.selection
        let chosen = items(ids)
        let urls = chosen.flatMap(\.fileURLs)
        let menu = NSMenu()

        menu.addItem(ActionItem(String(localized: "Quick Look"), symbol: "eye") { [weak self] in self?.quickLookSelection() })
        menu.addItem(ActionItem(String(localized: "Open"), symbol: "arrow.up.forward.app") { [weak self] in self?.open(ids) })
        if let first = urls.first {
            let openWith = NSMenuItem(title: String(localized: "Open With"), action: nil, keyEquivalent: "")
            openWith.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
            let sub = NSMenu()
            for app in NSWorkspace.shared.urlsForApplications(toOpen: first).prefix(12) {
                let item = ActionItem(FileManager.default.displayName(atPath: app.path)) {
                    NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: .init())
                }
                let icon = NSWorkspace.shared.icon(forFile: app.path)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
                sub.addItem(item)
            }
            openWith.submenu = sub
            menu.addItem(openWith)
            menu.addItem(ActionItem(String(localized: "Show in Finder"), symbol: "folder") { [weak self] in self?.reveal(ids) })
            if urls.count == 1 {
                menu.addItem(ActionItem(String(localized: "Rename…"), symbol: "pencil") { [weak self] in self?.rename(first) })
            }
            menu.addItem(ActionItem(String(localized: "Move to…"), symbol: "folder.badge.plus") { [weak self] in
                self?.transfer(urls, move: true)
            })
            menu.addItem(ActionItem(String(localized: "Copy to…"), symbol: "doc.on.doc.fill") { [weak self] in
                self?.transfer(urls, move: false)
            })
        }
        menu.addItem(ActionItem(String(localized: "Copy"), symbol: "doc.on.doc") { [weak self] in self?.copy(ids) })
        let shareItems: [Any] = urls.isEmpty ? chosen.map(\.plainText) : urls
        let share = NSSharingServicePicker(items: shareItems).standardShareMenuItem
        menu.addItem(share)

        menu.addItem(.separator())
        let pinned = chosen.allSatisfy(\.pinned)
        menu.addItem(ActionItem(pinned ? String(localized: "Unpin") : String(localized: "Pin"),
                                symbol: pinned ? "pin.slash" : "pin") { [weak self] in self?.store.togglePin(ids) })
        if chosen.count == 1, chosen[0].isStack {
            menu.addItem(ActionItem(String(localized: "Split Stack"), symbol: "square.split.2x1") { [weak self] in
                self?.store.split(id)
            })
        }
        if chosen.filter({ if case .files = $0.content { true } else { false } }).count > 1 {
            menu.addItem(ActionItem(String(localized: "Merge into Stack"), symbol: "square.stack") { [weak self] in
                self?.store.merge(ids)
            })
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem(String(localized: "Remove"), symbol: "xmark") { [weak self] in self?.store.remove(ids) })

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    func showMainMenu() {
        panel.makeKey() // "Import from iPhone or iPad" looks for a receiver in the key window
        let menu = NSMenu()
        let restore = ActionItem(String(localized: "Restore Removed Items"), symbol: "arrow.uturn.backward") { [weak self] in
            self?.store.restoreLastRemoved()
        }
        restore.isEnabled = !store.lastRemoved.isEmpty
        menu.addItem(restore)
        menu.addItem(ActionItem(String(localized: "Add from Clipboard"), symbol: "doc.on.clipboard") { [weak self] in
            self?.addFromClipboard()
        })
        // Continuity Camera: AppKit fills this with nearby iPhones and iPads.
        let importItem = NSMenuItem(title: String(localized: "Import from iPhone or iPad"), action: nil, keyEquivalent: "")
        importItem.identifier = NSMenuItem.importFromDeviceIdentifier
        menu.addItem(importItem)
        menu.addItem(.separator())
        menu.addItem(positionMenuItem())
        menu.addItem(sizeMenuItem())
        menu.addItem(.separator())
        let fileCount = store.items.filter { if case .files = $0.content { true } else { false } }.count
        let merge = ActionItem(String(localized: "Merge All into Stack"), symbol: "square.stack") { [weak self] in
            guard let self else { return }
            self.store.merge(Set(self.store.items.map(\.id)))
        }
        merge.isEnabled = fileCount > 1
        menu.addItem(merge)
        menu.addItem(ActionItem(String(localized: "Remove All"), symbol: "xmark") { [weak self] in
            self?.store.removeAll(includingPinned: false)
        })
        menu.addItem(.separator())
        let hide = ActionItem(String(localized: "Hide Shelf"), symbol: "sidebar.right") { [weak self] in
            guard let self else { return }
            self.hiddenByUser = !self.store.isEmpty
            self.hide()
        }
        if let hotkey = prefs.hotkey { hide.toolTip = hotkey.label }
        menu.addItem(hide)
        menu.addItem(.separator())
        menu.addItem(ActionItem(String(localized: "About Ledge"), symbol: "info.circle") { [weak self] in self?.onAbout?() })
        if let update = UpdateChecker.shared.menuItem() { menu.addItem(update) }
        menu.addItem(ActionItem(String(localized: "Settings…"), symbol: "gearshape") { [weak self] in self?.onOpenSettings?() })
        menu.addItem(.separator())
        menu.addItem(ActionItem(String(localized: "Quit Ledge"), symbol: "power") { NSApp.terminate(nil) })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// "Window Position ›": edge and place along it, grouped by edge.
    func positionMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: "Window Position"), action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "rectangle.lefthalf.inset.filled", accessibilityDescription: nil)
        let sub = NSMenu()
        for edge in ShelfEdge.allCases {
            let header = NSMenuItem.sectionHeader(title: edge == .left ? String(localized: "Left Edge of the Screen")
                                                                       : String(localized: "Right Edge of the Screen"))
            sub.addItem(header)
            for anchor in ShelfAnchor.allCases {
                let choice = ActionItem(anchor.title) { [weak self] in
                    self?.prefs.defaults.set(edge.rawValue, forKey: Preferences.Key.edge)
                    self?.prefs.defaults.set(anchor.rawValue, forKey: Preferences.Key.anchor)
                }
                choice.state = prefs.edge == edge && prefs.anchor == anchor ? .on : .off
                choice.indentationLevel = 1
                sub.addItem(choice)
            }
        }
        item.submenu = sub
        return item
    }

    /// "Window Size ›": tile size, and whether the shelf grows with its items.
    func sizeMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: "Window Size"), action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)
        let sub = NSMenu()
        for size in ShelfSize.allCases {
            let choice = ActionItem(size.title) { [weak self] in
                self?.prefs.defaults.set(size.rawValue, forKey: Preferences.Key.size)
            }
            choice.state = prefs.size == size ? .on : .off
            sub.addItem(choice)
        }
        sub.addItem(.separator())
        let grow = ActionItem(String(localized: "Grow with Items")) { [weak self] in
            guard let self else { return }
            self.prefs.defaults.set(!self.prefs.growWithItems, forKey: Preferences.Key.growWithItems)
        }
        grow.state = prefs.growWithItems ? .on : .off
        sub.addItem(grow)
        item.submenu = sub
        return item
    }
}

/// Menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, symbol: String? = nil, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func fire() { run() }
}
