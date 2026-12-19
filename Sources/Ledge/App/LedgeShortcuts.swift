import AppIntents

/// Ready-made shortcuts, available in Spotlight and Siri without setting anything up.
/// Phrases are translated in Resources/*.lproj/AppShortcuts.strings; short titles in Localizable.strings.
struct LedgeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShowShelfIntent(),
            phrases: ["Show \(.applicationName)", "Show the \(.applicationName) shelf"],
            shortTitle: "Show Ledge",
            systemImageName: "tray.and.arrow.down"
        )
        AppShortcut(
            intent: AddClipboardIntent(),
            phrases: ["Add clipboard to \(.applicationName)", "Put the clipboard on \(.applicationName)"],
            shortTitle: "Add Clipboard to Ledge",
            systemImageName: "doc.on.clipboard"
        )
        AppShortcut(
            intent: RestoreRemovedIntent(),
            phrases: ["Restore removed items in \(.applicationName)"],
            shortTitle: "Restore Removed Items",
            systemImageName: "arrow.uturn.backward"
        )
    }
}
