import Carbon.HIToolbox
import Foundation

/// Shortcuts offered in Settings. A fixed list avoids a custom recorder and keeps
/// every choice free of common system conflicts.
enum HotkeyPreset: String, CaseIterable, Identifiable {
    case none, controlOptionSpace, controlOptionCommandL, f5
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .controlOptionSpace: "⌃⌥Space"
        case .controlOptionCommandL: "⌃⌥⌘L"
        case .f5: "F5"
        }
    }

    var keyCode: UInt32? {
        switch self {
        case .none: nil
        case .controlOptionSpace: UInt32(kVK_Space)
        case .controlOptionCommandL: UInt32(kVK_ANSI_L)
        case .f5: UInt32(kVK_F5)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .none, .f5: 0
        case .controlOptionSpace: UInt32(controlKey | optionKey)
        case .controlOptionCommandL: UInt32(controlKey | optionKey | cmdKey)
        }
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

    /// Returns false when another app already owns the shortcut.
    @discardableResult
    func register(_ preset: HotkeyPreset, handler: @escaping () -> Void) -> Bool {
        unregister()
        guard let code = preset.keyCode else { return true }
        installIfNeeded()
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(code, preset.modifiers, EventHotKeyID(signature: signature, id: 1),
                                         GetApplicationEventTarget(), 0, &newRef)
        guard status == noErr, let newRef else { return false }
        ref = newRef
        self.handler = handler
        return true
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        handler = nil
    }
}
