import AppKit

/// Notices drags that start in any app.
///
/// A global monitor sees the mouse go down in other apps (no Accessibility permission
/// is needed for mouse events). While the button stays down, a short poll checks whether
/// the system drag pasteboard changed: that happens only when a real drag with content
/// starts, not when a window is moved or text is selected.
@MainActor
final class DragWatcher {
    struct Drag {
        var start: NSPoint
        var location: NSPoint
        var modifiers: NSEvent.ModifierFlags
        var sourceApp: String?
    }

    var onBegin: ((Drag) -> Void)?
    var onMove: ((Drag) -> Void)?
    var onEnd: ((Drag) -> Void)?

    private let dragPasteboard = NSPasteboard(name: .drag)
    private var monitor: Any?
    private var poll: Timer?
    private var countAtMouseDown = 0
    private var current: Drag?
    private var active = false

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDown() }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        poll?.invalidate()
        poll = nil
    }

    private func mouseDown() {
        countAtMouseDown = dragPasteboard.changeCount
        current = Drag(start: NSEvent.mouseLocation, location: NSEvent.mouseLocation,
                       modifiers: NSEvent.modifierFlags,
                       sourceApp: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        active = false
        poll?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    private func tick() {
        guard var drag = current else { return }
        drag.location = NSEvent.mouseLocation
        drag.modifiers = NSEvent.modifierFlags
        current = drag

        // Button released: the drag (if any) is over.
        if NSEvent.pressedMouseButtons & 1 == 0 {
            poll?.invalidate()
            poll = nil
            if active { onEnd?(drag) }
            active = false
            current = nil
            return
        }

        if active {
            onMove?(drag)
        } else if dragPasteboard.changeCount != countAtMouseDown, hypot(drag.location.x - drag.start.x,
                                                                         drag.location.y - drag.start.y) > 4 {
            active = true
            onBegin?(drag)
        }
    }
}
