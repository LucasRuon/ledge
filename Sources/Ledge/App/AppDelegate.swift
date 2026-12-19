import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = ShelfStore()
    lazy var shelf = ShelfController(store: store)
    private let prefs = Preferences.shared
    private var statusItem: NSStatusItem?
    private var settings: SettingsWindowController?
    private var bag: Set<AnyCancellable> = []
    private let clipboardWatcher = ClipboardWatcher()

    /// Another copy (say, /Applications and a build folder) already running: hand everything to it.
    private var runningCopy: NSRunningApplication?

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let me = NSRunningApplication.current
        // The copy launched first stays; same instant → lower process id. Every copy agrees on the winner.
        func launchedBefore(_ a: NSRunningApplication, _ b: NSRunningApplication) -> Bool {
            let da = a.launchDate ?? .distantPast, db = b.launchDate ?? .distantPast
            return da != db ? da < db : a.processIdentifier < b.processIdentifier
        }
        runningCopy = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != me.processIdentifier && !$0.isTerminated && launchedBefore($0, me) }
            .min(by: launchedBefore)
    }

    private var started = false
    private var pendingForwards = 0
    private var launchWindowOver = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard runningCopy != nil else { return startUp() }
        // Give URLs and files that launched this copy a moment to arrive and be forwarded.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.launchWindowOver = true
            self?.finishForwarding()
        }
    }

    /// Quits once everything reached the running copy; takes over if forwarding failed.
    private func finishForwarding() {
        guard launchWindowOver, pendingForwards == 0 else { return }
        if runningCopy?.isTerminated == true { runningCopy = nil } // it quit meanwhile: this copy runs instead
        if runningCopy != nil { NSApp.terminate(nil) } else { startUp() }
    }

    private func startUp() {
        guard !started else { return }
        started = true
        NSApp.mainMenu = makeMainMenu()
        NSApp.servicesProvider = ServicesProvider(shelf: shelf)
        NSUpdateDynamicServices()

        shelf.onOpenSettings = { [weak self] in self?.openSettings() }
        shelf.onAbout = { [weak self] in self?.showAbout() }
        clipboardWatcher.onDoubleCopy = { [weak self] in self?.shelf.addFromClipboard() }
        let gesture = HotKeyCenter.shared.gesture
        gesture.onDoubleTap = { [weak self] in self?.shelf.addFromClipboard() }
        gesture.onLongPress = { [weak self] in
            guard let self else { return }
            self.store.restoreLastRemoved()
            self.shelf.show()
        }
        shelf.start()
        IntentBridge.shelf = shelf
        UpdateChecker.shared.start()
        applyPreferences()
        prefs.changed
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] in self?.applyPreferences() }
            .store(in: &bag)

        if !prefs.defaults.bool(forKey: Preferences.Key.welcomed) {
            prefs.defaults.set(true, forKey: Preferences.Key.welcomed)
            openSettings()
        }
    }

    /// Opening the app again (Finder, Spotlight) while it runs shows Settings: the menu bar icon may be hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    /// Files opened with Ledge (Finder's Open With, `open -a Ledge`, a Quick Action) land on the shelf;
    /// `ledge://` links run commands.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let copy = runningCopy, !copy.isTerminated, let bundle = copy.bundleURL {
            pendingForwards += 1
            NSWorkspace.shared.open(urls, withApplicationAt: bundle, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.pendingForwards -= 1
                    if error != nil {
                        // The running copy did not take them: this copy becomes the one that runs.
                        self.runningCopy = nil
                        self.startUp()
                        self.application(application, open: urls)
                    }
                    self.finishForwarding()
                }
            }
            return
        }
        runningCopy = nil
        // Temporary files (a PDF from the print dialog, for example) disappear soon: keep a copy.
        let files = urls.filter(\.isFileURL).map { store.keepingCopyIfTemporary($0) }
        if !files.isEmpty {
            store.add(files: files, stack: prefs.stackFiles, resolveAliases: prefs.resolveAliases)
            shelf.show()
        }
        for url in urls where url.scheme?.lowercased() == "ledge" {
            URLCommand(url)?.run(shelf: shelf)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard runningCopy == nil else { return } // never touch the running copy's data
        store.save()
        store.cleanInbox()
    }

    private var registeredHotkey: Hotkey??

    private func applyPreferences() {
        NSApp.appearance = prefs.appearance.nsAppearance
        if prefs.showMenuBarIcon { installStatusItem() } else { removeStatusItem() }
        let hotkey = prefs.hotkey
        if registeredHotkey != .some(hotkey) {
            registeredHotkey = .some(hotkey)
            HotKeyCenter.shared.register(hotkey) { [weak self] in self?.shelf.toggle() }
        }
        clipboardWatcher.isEnabled = prefs.doubleCopy
    }

    // MARK: Menu bar

    private func installStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "tray.and.arrow.down.fill",
                                     accessibilityDescription: "Ledge")
        item.button?.image?.isTemplate = true
        item.menu = makeStatusMenu()
        if let button = item.button {
            let drop = StatusDropView(frame: button.bounds) { [weak self] pasteboard in
                guard let self else { return false }
                return self.shelf.accept(pasteboard, showing: true)
            }
            drop.autoresizingMask = [.width, .height]
            button.addSubview(drop)
        }
        statusItem = item
    }

    private func removeStatusItem() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }

    func openSettings() {
        if settings == nil { settings = SettingsWindowController(store: store) }
        settings?.present()
    }

    /// Minimal main menu so standard shortcuts (⌘Q, ⌘W, copy/paste in text fields) work in Settings.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(ActionItem(String(localized: "About Ledge")) { [weak self] in self?.showAbout() })
        appMenu.addItem(.separator())
        let settingsItem = ActionItem(String(localized: "Settings…")) { [weak self] in self?.openSettings() }
        settingsItem.keyEquivalent = ","
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: String(localized: "Quit Ledge"), action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(NSMenuItem(title: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)),
                                keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: String(localized: "Window"))
        window.addItem(NSMenuItem(title: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)),
                                  keyEquivalent: "w"))
        windowItem.submenu = window
        main.addItem(windowItem)
        return main
    }

    func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: String(localized: "A shelf for everything you drag.\nFree and open source."),
                                         attributes: [.font: NSFont.systemFont(ofSize: 11),
                                                      .foregroundColor: NSColor.secondaryLabelColor]),
        ])
    }
}

extension AppDelegate: NSMenuDelegate {
    /// Rebuilt each time so titles and enabled states are current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let update = UpdateChecker.shared.menuItem() {
            menu.addItem(update)
            menu.addItem(.separator())
        }
        let toggle = ActionItem(shelf.isVisible ? String(localized: "Hide Shelf") : String(localized: "Show Shelf"),
                                symbol: "sidebar.right") { [weak self] in self?.shelf.toggle() }
        if let hotkey = prefs.hotkey { toggle.toolTip = hotkey.label }
        menu.addItem(toggle)
        menu.addItem(ActionItem(String(localized: "Add from Clipboard"), symbol: "doc.on.clipboard") { [weak self] in
            self?.shelf.addFromClipboard()
        })
        let restore = ActionItem(String(localized: "Restore Removed Items"), symbol: "arrow.uturn.backward") { [weak self] in
            self?.store.restoreLastRemoved()
        }
        restore.isEnabled = !store.lastRemoved.isEmpty
        menu.addItem(restore)
        menu.addItem(.separator())
        menu.addItem(shelf.positionMenuItem())
        menu.addItem(shelf.sizeMenuItem())
        menu.addItem(.separator())
        menu.addItem(ActionItem(String(localized: "Settings…"), symbol: "gearshape") { [weak self] in self?.openSettings() })
        menu.addItem(ActionItem(String(localized: "About Ledge"), symbol: "info.circle") { [weak self] in self?.showAbout() })
        menu.addItem(ActionItem(String(localized: "Quit Ledge"), symbol: "power") { NSApp.terminate(nil) })
    }
}

/// Services menu: "Add to Ledge" for files and text selected in any app.
final class ServicesProvider: NSObject {
    private let shelf: ShelfController
    init(shelf: ShelfController) { self.shelf = shelf }

    @objc func addToLedge(_ pasteboard: NSPasteboard, userData: String?,
                          error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        MainActor.assumeIsolated {
            if PasteboardImporter.read(pasteboard, into: shelf.store, stack: shelf.prefs.stackFiles) {
                shelf.show()
            } else {
                error.pointee = String(localized: "Nothing that Ledge can hold was selected.") as NSString
            }
        }
    }
}
