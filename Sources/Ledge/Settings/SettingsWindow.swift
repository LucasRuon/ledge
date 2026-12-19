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
            Tab(String(localized: "Shelf"), systemImage: "sidebar.right") { ShelfSettings() }
            Tab(String(localized: "Ignored Apps"), systemImage: "hand.raised") { IgnoredAppsSettings() }
        }
        .frame(width: 560, height: 520)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @AppStorage(Preferences.Key.menuBarIcon) private var menuBarIcon = true
    @AppStorage(Preferences.Key.doubleCopy) private var doubleCopy = false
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
                LabeledContent(String(localized: "Show or hide the shelf")) { ShortcutRecorder() }
                Toggle(String(localized: "Press ⌘C twice to put a copy on the shelf"), isOn: $doubleCopy)
            }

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

// MARK: - Shelf

private struct ShelfSettings: View {
    @AppStorage(Preferences.Key.appear) private var appear = AppearMode.dragStart.rawValue
    @AppStorage(Preferences.Key.edge) private var edge = ShelfEdge.right.rawValue
    @AppStorage(Preferences.Key.anchor) private var anchor = ShelfAnchor.center.rawValue
    @AppStorage(Preferences.Key.size) private var size = ShelfSize.regular.rawValue
    @AppStorage(Preferences.Key.skipKey) private var skipKey = SkipKey.function.rawValue
    @AppStorage(Preferences.Key.removeOnDragOut) private var removeOnDragOut = true
    @AppStorage(Preferences.Key.stackFiles) private var stackFiles = true
    @AppStorage(Preferences.Key.previews) private var previews = true
    @AppStorage(Preferences.Key.resolveAliases) private var resolveAliases = true
    @AppStorage(Preferences.Key.autoHide) private var autoHide = true
    @AppStorage(Preferences.Key.edgeReveal) private var edgeReveal = true

    var body: some View {
        Form {
            Section(String(localized: "Appearance")) {
                Picker(String(localized: "Show the shelf"), selection: $appear) {
                    ForEach(AppearMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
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
                Picker(String(localized: "Hold to keep the shelf away"), selection: $skipKey) {
                    ForEach(SkipKey.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle(String(localized: "Hide the shelf when you are not dragging"), isOn: $autoHide)
                if autoHide {
                    Toggle(String(localized: "Bring it back when the pointer touches the screen edge"), isOn: $edgeReveal)
                }
            }

            Section(String(localized: "Items")) {
                Toggle(String(localized: "Remove items after dragging them out"), isOn: $removeOnDragOut)
                Text("Pinned items always stay on the shelf.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(String(localized: "Group files dropped together into a stack"), isOn: $stackFiles)
                Toggle(String(localized: "Show previews instead of file icons"), isOn: $previews)
                Toggle(String(localized: "Replace aliases with their original files"), isOn: $resolveAliases)
            }

            Section {
                Text("Files stay where they are: Ledge keeps a reference, not a copy. If you delete the original, it is gone from the shelf too.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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
