import AppKit

/// Detects "copy twice quickly" without reading the keyboard.
///
/// Pressing ⌘C twice writes the clipboard twice in a row. Watching the clipboard's change
/// counter for two changes within a short window needs no Accessibility permission and
/// never looks at what was copied until the second copy happens.
@MainActor
final class ClipboardWatcher {
    var onDoubleCopy: (() -> Void)?
    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            isEnabled ? start() : stop()
        }
    }

    private let pasteboard = NSPasteboard.general
    private var timer: Timer?
    private var lastCount = 0
    private var lastChange: TimeInterval = 0
    /// The longest gap between the two copies.
    var window: TimeInterval = 0.6

    private func start() {
        lastCount = pasteboard.changeCount
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Exposed for the self test.
    func tick(now: TimeInterval = ProcessInfo.processInfo.systemUptime, count: Int? = nil) {
        let current = count ?? pasteboard.changeCount
        guard current != lastCount else { return }
        lastCount = current
        if now - lastChange <= window {
            lastChange = 0
            onDoubleCopy?()
        } else {
            lastChange = now
        }
    }
}
