import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController: NSWindowController {
    convenience init(store: ShelfStore) {
        let host = NSHostingController(rootView: SettingsView())
        let window = NSWindow(contentViewController: host)
        window.title = String(localized: "Ledge Settings")
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 560, height: 520))
        self.init(window: window)
    }

    func present() {
        window?.center()
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab(String(localized: "General"), systemImage: "gearshape") { GeneralSettings() }
            Tab(String(localized: "Behavior"), systemImage: "slider.horizontal.3") { BehaviorSettings() }
            Tab(String(localized: "Force Click"), systemImage: "hand.tap") { ForceClickSettings() }
            Tab(String(localized: "Advanced"), systemImage: "gearshape.2") { AdvancedSettings() }
            Tab(String(localized: "Extensions"), systemImage: "puzzlepiece.extension") { ExtensionsSettings() }
        }
        .frame(width: 580, height: 580)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @AppStorage(Preferences.Key.menuBarIcon) private var menuBarIcon = true
    @AppStorage(Preferences.Key.appearance) private var appearance = AppAppearance.system.rawValue
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var language = AppLanguage.saved()

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.tint)
                        .frame(width: 52, height: 52)
                        .glassEffect(.regular.tint(.accentColor.opacity(0.2)), in: .rect(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Start dragging anything")
                            .font(.headline)
                        Text("Ledge appears at the edge of the screen. Drop files, text or links on it, go wherever you need, then drag them out again.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                Toggle(String(localized: "Open at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                Toggle(String(localized: "Show icon in the menu bar"), isOn: $menuBarIcon)
                if !menuBarIcon {
                    Text("Open Ledge again from Finder or Spotlight to see Settings.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker(String(localized: "Appearance"), selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0.rawValue) }
                }
            }

            UpdatesSection()

            Section {
                Picker(String(localized: "Language"), selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: language) { _, value in value.save() }
                if language.requiresRelaunch {
                    HStack {
                        Text("Ledge will use the new language after it restarts.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(String(localized: "Restart Now")) { relaunch() }
                            .buttonStyle(.glassProminent)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

// MARK: - Behavior

private struct BehaviorSettings: View {
    @AppStorage(Preferences.Key.appear) private var appear = AppearMode.dragStart.rawValue
    @AppStorage(Preferences.Key.edge) private var edge = ShelfEdge.right.rawValue
    @AppStorage(Preferences.Key.anchor) private var anchor = ShelfAnchor.center.rawValue
    @AppStorage(Preferences.Key.size) private var size = ShelfSize.regular.rawValue
    @AppStorage(Preferences.Key.growWithItems) private var growWithItems = true
    @AppStorage(Preferences.Key.skipKey) private var skipKey = SkipKey.function.rawValue
    @AppStorage(Preferences.Key.autoHide) private var autoHide = false
    @AppStorage(Preferences.Key.edgeReveal) private var edgeReveal = true
    @State private var editingIgnored = false

    var body: some View {
        Form {
            Section {
                Picker(String(localized: "Show the shelf"), selection: $appear) {
                    ForEach(AppearMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker(String(localized: "Hold to keep the shelf away"), selection: $skipKey) {
                    ForEach(SkipKey.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Text("An empty shelf stays hidden until you drag something. Once it holds items, it stays on screen until you take them all off.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(String(localized: "Hide it between drags even when it holds items"), isOn: $autoHide)
                if autoHide {
                    Toggle(String(localized: "Bring it back when the pointer touches the screen edge"), isOn: $edgeReveal)
                }
            }

            Section(String(localized: "Window")) {
                Picker(String(localized: "Screen edge"), selection: $edge) {
                    ForEach(ShelfEdge.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker(String(localized: "Position"), selection: $anchor) {
                    ForEach(ShelfAnchor.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker(String(localized: "Size"), selection: $size) {
                    ForEach(ShelfSize.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Toggle(String(localized: "Grow with items (otherwise sized for three)"), isOn: $growWithItems)
            }

            Section {
                LabeledContent(String(localized: "Keyboard shortcut")) { ShortcutRecorder() }
                LabeledContent(String(localized: "Ignored apps")) {
                    Button(String(localized: "Edit…")) { editingIgnored = true }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $editingIgnored) {
            VStack(spacing: 0) {
                IgnoredAppsSettings()
                HStack {
                    Spacer()
                    Button(String(localized: "Done")) { editingIgnored = false }
                        .keyboardShortcut(.defaultAction)
                }
                .padding()
            }
            .frame(width: 460, height: 440)
        }
    }
}

// MARK: - Force Click

private struct ForceClickSettings: View {
    @AppStorage(Preferences.Key.forceClick) private var forceClick = ForceClickAction.quickLook.rawValue
    @AppStorage(Preferences.Key.haptics) private var haptics = true

    var body: some View {
        Form {
            Section {
                Picker(String(localized: "Force click an item to"), selection: $forceClick) {
                    ForEach(ForceClickAction.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle(String(localized: "Haptic feedback when dropping on Ledge"), isOn: $haptics)
                Text("Needs a Force Touch trackpad.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Advanced

private struct AdvancedSettings: View {
    @AppStorage(Preferences.Key.removeOnDragOut) private var removeOnDragOut = true
    @AppStorage(Preferences.Key.stackFiles) private var stackFiles = true
    @AppStorage(Preferences.Key.previews) private var previews = true
    @AppStorage(Preferences.Key.resolveAliases) private var resolveAliases = true
    @AppStorage(Preferences.Key.alternateFormat) private var alternateFormat = AlternateFormat.none.rawValue
    @AppStorage(Preferences.Key.reduceMotion) private var reduceMotion = false
    @AppStorage(Preferences.Key.doubleCopy) private var doubleCopy = false

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Remove items after dragging them out"), isOn: $removeOnDragOut)
                Text("Hold fn while you drop to do the opposite this time. Pinned items always stay.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(String(localized: "Group files dropped together into a stack"), isOn: $stackFiles)
                Toggle(String(localized: "Show previews instead of file icons"), isOn: $previews)
                Toggle(String(localized: "Replace aliases with their original files"), isOn: $resolveAliases)
            }

            Section {
                Picker(String(localized: "Also offer dragged images as"), selection: $alternateFormat) {
                    ForEach(AlternateFormat.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Text("Offered together with the original file. The receiving app picks the type it prefers.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle(String(localized: "Press ⌘C twice to put a copy on the shelf"), isOn: $doubleCopy)
                Toggle(String(localized: "Reduce motion"), isOn: $reduceMotion)
                Text("Files stay where they are: Ledge keeps a reference, not a copy. If you delete the original, it is gone from the shelf too.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Updates

private struct UpdatesSection: View {
    @AppStorage(Preferences.Key.checkForUpdates) private var checkForUpdates = false
    @ObservedObject private var checker = UpdateChecker.shared

    var body: some View {
        Section {
            Toggle(isOn: $checkForUpdates) {
                Text("Check for updates once a day")
                Text("Asks GitHub for the latest release. Nothing else is sent, and Ledge never installs anything on its own.")
            }
            LabeledContent {
                HStack(spacing: 8) {
                    if checker.status == .checking { ProgressView().controlSize(.small) }
                    Button(String(localized: "Check Now")) { Task { await checker.check() } }
                        .disabled(checker.status == .checking)
                }
            } label: {
                Text(String(format: String(localized: "Version %@"), checker.currentVersion))
                switch checker.status {
                case .upToDate: Text("Ledge is up to date.")
                case .failed: Text("Could not reach GitHub. Try again later.")
                case .available(let release):
                    Button(String(format: String(localized: "Ledge %@ Is Available…"), release.version)) {
                        NSWorkspace.shared.open(release.page)
                    }
                    .buttonStyle(.link)
                default: EmptyView()
                }
            }
        }
    }
}

// MARK: - Extensions

private struct ExtensionsSettings: View {
    @State private var pdfInstalled = Integrations.isPDFServiceInstalled
    @State private var shareEnabled = Integrations.isShareExtensionEnabled
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if shareEnabled {
                        Label(String(localized: "On"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button(String(localized: "Turn On…")) { Integrations.openShareExtensionSettings() }
                            .buttonStyle(.glassProminent)
                    }
                } label: {
                    Text("Share › Ledge")
                    Text(shareEnabled
                         ? String(localized: "Share files, links, text and images to Ledge from any app's share menu.")
                         : String(localized: "Off. Turn on Ledge in System Settings › General › Login Items & Extensions › Sharing."))
                }
            }

            Section {
                LabeledContent {
                    Button(String(localized: "Open Shortcuts")) { Integrations.openShortcuts() }
                } label: {
                    Text("Shortcuts actions")
                    Text("Search for “Ledge” in the Shortcuts app. “Show Ledge” and “Add clipboard to Ledge” also work in Spotlight and with Siri.")
                }
            }

            Section {
                LabeledContent {
                    Button(pdfInstalled ? String(localized: "Remove") : String(localized: "Install")) { togglePDF() }
                } label: {
                    Text("PDF Service")
                    Text("Send PDFs to Ledge from any print dialog (PDF menu › Ledge).")
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            }

            Section {
                LabeledContent {
                    Button(String(localized: "Keyboard Settings…")) { Integrations.openServicesSettings() }
                } label: {
                    Text("Services and Quick Actions")
                    Text("Select files or text in any app and choose “Add to Ledge” from the right-click menu. Turn it on or give it a shortcut in Keyboard Settings › Services.")
                }
            }

            Section(String(localized: "Automation")) {
                Text("Shortcuts, scripts and launchers can use ledge:// links, for example ledge://add?text=Hello or ledge://toggle.")
                    .font(.callout).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
        // Coming back from System Settings: show the new state.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            shareEnabled = Integrations.isShareExtensionEnabled
        }
    }

    private func togglePDF() {
        do {
            if pdfInstalled { try Integrations.removePDFService() } else { try Integrations.installPDFService() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        pdfInstalled = Integrations.isPDFServiceInstalled
    }
}

// MARK: - Ignored apps

private struct IgnoredAppsSettings: View {
    @State private var apps: [String] = Preferences.shared.ignoredApps
    @State private var selection: String?

    var body: some View {
        Form {
            Section {
                Text("The shelf does not appear for drags that start in these apps.")
                    .font(.callout).foregroundStyle(.secondary)
                List(selection: $selection) {
                    ForEach(apps, id: \.self) { id in
                        AppRow(bundleID: id).tag(id)
                    }
                }
                .frame(minHeight: 260)
                HStack(spacing: 6) {
                    Button { add() } label: { Image(systemName: "plus") }
                        .help(String(localized: "Add App"))
                    Button { remove() } label: { Image(systemName: "minus") }
                        .disabled(selection == nil)
                        .help(String(localized: "Remove App"))
                    Spacer()
                }
                .buttonStyle(.glass)
            }
        }
        .formStyle(.grouped)
    }

    private func save() {
        Preferences.shared.ignoredApps = apps
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Ignore")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !apps.contains(id) { apps.append(id) }
        }
        save()
    }

    private func remove() {
        guard let selection else { return }
        apps.removeAll { $0 == selection }
        self.selection = nil
        save()
    }
}

private struct AppRow: View {
    let bundleID: String

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 20, height: 20)
            } else {
                Image(systemName: "app.dashed").frame(width: 20, height: 20)
            }
            Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID)
        }
    }
}
