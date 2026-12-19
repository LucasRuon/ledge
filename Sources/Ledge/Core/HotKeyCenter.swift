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
    private var installed = false
    private let signature: OSType = 0x4C45_4447 // "LEDG"

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKeyCenter.shared.handler?() } }
            return noErr
        }, 1, &spec, nil, nil)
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
