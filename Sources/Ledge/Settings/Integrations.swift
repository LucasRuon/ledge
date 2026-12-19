import AppKit

/// Optional system integrations offered in Settings › Extensions.
@MainActor
enum Integrations {
    /// Print dialogs list the apps and aliases in this folder under their PDF menu.
    static var pdfServicesFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/PDF Services", isDirectory: true)
    }

    static var pdfServiceLink: URL { pdfServicesFolder.appendingPathComponent("Ledge") }

    enum PDFServiceState: Equatable { case notInstalled, installed, outdated, conflict }

    /// Installed only when the link points at this copy of the app; anything else named "Ledge" is not ours.
    static var pdfServiceState: PDFServiceState {
        let fm = FileManager.default
        if let target = try? fm.destinationOfSymbolicLink(atPath: pdfServiceLink.path) {
            let resolved = URL(fileURLWithPath: target, relativeTo: pdfServicesFolder).standardizedFileURL
            if resolved.resolvingSymlinksInPath() == Bundle.main.bundleURL.resolvingSymlinksInPath() { return .installed }
            // Another copy of Ledge (same bundle id) is ours to update. A link whose target cannot be
            // checked (missing, on an unplugged disk) is left alone, like anything else that is not ours.
            if let other = Bundle(url: resolved), other.bundleIdentifier == Bundle.main.bundleIdentifier { return .outdated }
            return .conflict
        }
        return fm.fileExists(atPath: pdfServiceLink.path) ? .conflict : .notInstalled
    }

    static var isPDFServiceInstalled: Bool { pdfServiceState == .installed }

    struct ConflictError: LocalizedError {
        var errorDescription: String? {
            String(localized: "Something else named “Ledge” is already in your PDF Services folder. Ledge left it untouched.")
        }
    }

    /// Adds "Ledge" to the PDF menu of print dialogs; the printed PDF lands on the shelf.
    static func installPDFService() throws {
        switch pdfServiceState {
        case .installed: return
        case .conflict: throw ConflictError()
        case .outdated: try FileManager.default.removeItem(at: pdfServiceLink)
        case .notInstalled: break
        }
        try FileManager.default.createDirectory(at: pdfServicesFolder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: pdfServiceLink, withDestinationURL: Bundle.main.bundleURL)
    }

    /// Removes only Ledge's own link.
    static func removePDFService() throws {
        switch pdfServiceState {
        case .installed, .outdated: try FileManager.default.removeItem(at: pdfServiceLink)
        case .conflict: throw ConflictError()
        case .notInstalled: break
        }
    }

    static let shareExtensionID = "io.github.lucasruon.ledge.share"

    /// macOS offers the share extension only while it's turned on.
    static var isShareExtensionEnabled: Bool {
        NSSharingService(named: NSSharingService.Name(shareExtensionID)) != nil
    }

    /// System Settings › General › Login Items & Extensions › Sharing.
    static func openShareExtensionSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.share-services",
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
        ]
        for link in candidates {
            if let url = URL(string: link), NSWorkspace.shared.open(url) { return }
        }
    }

    static func openShortcuts() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Where the user turns "Add to Ledge" on or off and gives it a shortcut.
    static func openServicesSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts") {
            NSWorkspace.shared.open(url)
        }
    }
}
