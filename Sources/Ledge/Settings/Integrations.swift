import AppKit

/// Optional system integrations offered in Settings › Extensions.
@MainActor
enum Integrations {
    /// Print dialogs list the apps and aliases in this folder under their PDF menu.
    static var pdfServicesFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/PDF Services", isDirectory: true)
    }

    static var pdfServiceLink: URL { pdfServicesFolder.appendingPathComponent("Ledge") }

    static var isPDFServiceInstalled: Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: pdfServiceLink.path)) != nil
    }

    /// Adds "Ledge" to the PDF menu of print dialogs; the printed PDF lands on the shelf.
    static func installPDFService() throws {
        try FileManager.default.createDirectory(at: pdfServicesFolder, withIntermediateDirectories: true)
        if isPDFServiceInstalled { try FileManager.default.removeItem(at: pdfServiceLink) }
        try FileManager.default.createSymbolicLink(at: pdfServiceLink, withDestinationURL: Bundle.main.bundleURL)
    }

    static func removePDFService() throws {
        if isPDFServiceInstalled { try FileManager.default.removeItem(at: pdfServiceLink) }
    }

    /// Where the user turns "Add to Ledge" on or off and gives it a shortcut.
    static func openServicesSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts") {
            NSWorkspace.shared.open(url)
        }
    }
}
