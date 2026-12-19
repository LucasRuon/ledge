import AppKit
import SwiftUI

// MARK: - Dragging out

/// Transparent AppKit layer over each tile. AppKit is used here because SwiftUI's drag API
/// carries one item and does not report where it landed; a stack needs many files and
/// "remove after dragging out" needs the outcome.
struct TileInteraction: NSViewRepresentable {
    let itemID: UUID
    let controller: ShelfController

    func makeNSView(context: Context) -> TileMouseView {
        let view = TileMouseView()
        view.itemID = itemID
        view.controller = controller
        return view
    }

    func updateNSView(_ view: TileMouseView, context: Context) {
        view.itemID = itemID
        view.controller = controller
    }
}

final class TileMouseView: NSView, NSDraggingSource {
    var itemID = UUID()
    weak var controller: ShelfController?
    private var downEvent: NSEvent?
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Leaves the hover buttons' column (top trailing corner) to SwiftUI.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let hovered = MainActor.assumeIsolated { controller?.isHovered(itemID) ?? false }
        if hovered, Self.hoverButtonRects(in: bounds, flipped: isFlipped).contains(where: { $0.contains(local) }) { return nil }
        return super.hitTest(point)
    }

    /// Frames of HoverControls' three buttons: 18 pt circles, 3 pt apart, inset 2 pt from the top trailing corner.
    static func hoverButtonRects(in bounds: NSRect, flipped: Bool) -> [NSRect] {
        (0..<3).map { index in
            let top = 2 + CGFloat(index) * (18 + 3)
            let y = flipped ? top : bounds.height - top - 18
            return NSRect(x: bounds.width - 2 - 18, y: y, width: 18, height: 18)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        MainActor.assumeIsolated { controller?.setHovered(itemID) }
    }

    override func mouseExited(with event: NSEvent) {
        MainActor.assumeIsolated { controller?.endHover(itemID) }
    }

    /// A firm press (Force Touch) previews the item, as in Finder.
    override func pressureChange(with event: NSEvent) {
        guard event.stage == 2, !forcePressed else { return }
        forcePressed = true
        MainActor.assumeIsolated { controller?.forceClick(itemID) }
    }
    private var forcePressed = false

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragging = false
        forcePressed = false
        MainActor.assumeIsolated {
            controller?.click(itemID, modifiers: event.modifierFlags, count: event.clickCount)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let down = downEvent else { return }
        let a = down.locationInWindow, b = event.locationInWindow
        guard hypot(a.x - b.x, a.y - b.y) > 3 else { return }
        dragging = true
        MainActor.assumeIsolated { startDrag(event) }
    }

    override func mouseUp(with event: NSEvent) {
        if !dragging { MainActor.assumeIsolated { controller?.clickEnded(itemID, modifiers: event.modifierFlags) } }
        downEvent = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        MainActor.assumeIsolated { controller?.showItemMenu(for: itemID, event: event, in: self) }
    }

    @MainActor
    private func startDrag(_ event: NSEvent) {
        guard let controller else { return }
        let items = controller.itemsForDrag(startingAt: itemID)
        var dragItems: [NSDraggingItem] = []
        var offset: CGFloat = 0
        for item in items {
            let image = controller.dragImage(for: item)
            for writer in controller.dragWriters(for: item) {
                let dragItem = NSDraggingItem(pasteboardWriter: writer)
                let side = min(bounds.width, 64)
                let frame = NSRect(x: (bounds.width - side) / 2 + offset, y: (bounds.height - side) / 2 - offset,
                                   width: side, height: side)
                dragItem.setDraggingFrame(frame, contents: image)
                dragItems.append(dragItem)
                offset = min(offset + 4, 16)
            }
        }
        guard !dragItems.isEmpty else { return }
        let session = beginDraggingSession(with: dragItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
        controller.dragOutBegan(items.map(\.id))
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Inside Ledge a drag is a no-op; elsewhere the destination decides (move, copy, link).
        context == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        MainActor.assumeIsolated { controller?.dragOutEnded(operation: operation) }
    }
}

// MARK: - Dropping in

/// Root view of the panel: accepts drops anywhere on the shelf and hosts the SwiftUI content.
final class DropTargetView: NSView {
    weak var controller: ShelfController?

    init(content: NSView) {
        super.init(frame: .zero)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        registerForDraggedTypes(PasteboardImporter.readableTypes)
        // .activeAlways: the panel never activates the app, but it still needs enter/exit.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func mouseEntered(with event: NSEvent) {
        MainActor.assumeIsolated { controller?.pointerInside(true) }
    }

    override func mouseExited(with event: NSEvent) {
        MainActor.assumeIsolated { controller?.pointerInside(false) }
    }

    private func isOwnDrag(_ info: NSDraggingInfo) -> Bool {
        (info.draggingSource as? NSView)?.window === window
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isOwnDrag(sender) else { return [] }
        MainActor.assumeIsolated { controller?.setDropTargeted(true) }
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isOwnDrag(sender) ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        MainActor.assumeIsolated { controller?.setDropTargeted(false) }
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        MainActor.assumeIsolated {
            controller?.setDropTargeted(false)
            return controller?.accept(sender.draggingPasteboard) ?? false
        }
    }
}
