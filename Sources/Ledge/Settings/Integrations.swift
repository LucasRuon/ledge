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
            // Another copy of Ledge (same bundle id) is ours to update. A broken link to a "Ledge.app"
            // that no longer exists is a leftover of a removed copy. Anything else belongs to someone else.
            if let other = Bundle(url: resolved) {
                return other.bundleIdentifier == Bundle.main.bundleIdentifier ? .outdated : .conflict
            }
            let dangling = !fm.fileExists(atPath: resolved.path)
            return dangling && resolved.lastPathComponent == "Ledge.app" ? .outdated : .conflict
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

    /// Where the user turns "Add to Ledge" on or off and gives it a shortcut.
    static func openServicesSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts") {
            NSWorkspace.shared.open(url)
        }
    }
}
