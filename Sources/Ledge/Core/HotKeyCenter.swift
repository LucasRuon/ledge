import AppKit
import Carbon.HIToolbox

/// A global shortcut as Carbon expects it, plus the label shown in Settings.
struct Hotkey: Equatable, Codable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String

    static let defaultToggle = Hotkey(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥Space")

    /// Builds a shortcut from a key press. Requires a modifier unless it is a function key.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let code = Int(event.keyCode)
        let isFunctionKey = Self.functionKeys[code] != nil
        guard !flags.isEmpty || isFunctionKey else { return nil }
        var carbon = 0
        if flags.contains(.command) { carbon |= cmdKey }
        if flags.contains(.option) { carbon |= optionKey }
        if flags.contains(.control) { carbon |= controlKey }
        if flags.contains(.shift) { carbon |= shiftKey }
        keyCode = UInt32(code)
        modifiers = UInt32(carbon)
        label = Self.symbols(for: flags) + Self.keyName(code: code, event: event)
    }

    init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    static func symbols(for flags: NSEvent.ModifierFlags) -> String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
        kVK_F19: "F19",
    ]

    private static let namedKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    private static func keyName(code: Int, event: NSEvent) -> String {
        if let name = functionKeys[code] ?? namedKeys[code] { return name }
        return (event.charactersIgnoringModifiers ?? "?").uppercased()
    }
}

/// Carbon global shortcuts need no Accessibility permission.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var ref: EventHotKeyRef?
    private var handler: (() -> Void)?
    /// Tells taps, double taps and long presses apart. `handler` is the plain tap.
    let gesture = HotkeyGesture()

    private init() {
        gesture.onTap = { [weak self] in self?.handler?() }
    }
    private var installed = false
    private let signature: OSType = 0x4C45_4447 // "LEDG"

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // When the key actually went down or up (same clock as systemUptime), even if the
            // main thread was busy and the events queued up.
            let uptime = ProcessInfo.processInfo.systemUptime
            let stamp = GetEventTime(event)
            let now = stamp > 0 && stamp <= uptime ? stamp : uptime
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let center = HotKeyCenter.shared
                    pressed ? center.gesture.press(at: now) : center.gesture.release(at: now)
                }
            }
            return noErr
        }, 2, &specs, nil, nil)
    }

    /// Registers the shortcut, or clears it when nil. Returns false when another app already owns it.
    @discardableResult
    func register(_ hotkey: Hotkey?, handler: @escaping () -> Void) -> Bool {
        unregister()
        guard let hotkey else { return true }
        installIfNeeded()
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(hotkey.keyCode, hotkey.modifiers, EventHotKeyID(signature: signature, id: 1),
                                         GetApplicationEventTarget(), 0, &newRef)
        current = hotkey
        self.handler = handler
        guard status == noErr, let newRef else { return false }
        ref = newRef
        return true
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        handler = nil
        current = nil
    }

    private var current: Hotkey?

    var isRegistered: Bool { ref != nil }

    /// While recording a new shortcut, the old one must not fire.
    func suspend() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    func resume() {
        guard ref == nil, let current, let handler else { return }
        register(current, handler: handler)
    }
}

/// Single tap, double tap or long press of the global shortcut.
@MainActor
final class HotkeyGesture {
    var onTap: (() -> Void)?
    var onDoubleTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    var longPressDuration: TimeInterval = 0.5
    var doubleTapWindow: TimeInterval = 0.35

    private var downAt: TimeInterval?
    private var lastTapAt: TimeInterval = -.infinity
    private var consumed = false
    private var timer: Timer?

    func press(at time: TimeInterval) {
        guard downAt == nil else { return } // ignore key repeat
        downAt = time
        consumed = false
        timer?.invalidate()
        let timer = Timer(timeInterval: longPressDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.fireLongPress() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func release(at time: TimeInterval) {
        timer?.invalidate()
        timer = nil
        guard let down = downAt else { return }
        downAt = nil
        if consumed { return }
        if time - down >= longPressDuration {
            fireLongPress()
        } else if time - lastTapAt <= doubleTapWindow {
            lastTapAt = -.infinity
            onDoubleTap?()
        } else {
            lastTapAt = time
            onTap?()
        }
    }

    private func fireLongPress() {
        guard !consumed else { return }
        consumed = true
        lastTapAt = -.infinity
        onLongPress?()
    }
}
