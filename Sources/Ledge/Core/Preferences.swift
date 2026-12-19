import AppKit
import Combine

/// When the shelf appears on its own.
enum AppearMode: String, CaseIterable, Identifiable {
    case dragStart, atPointer, screenEdge, shortcutOnly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dragStart: String(localized: "When a drag starts")
        case .atPointer: String(localized: "When a drag starts, next to the pointer")
        case .screenEdge: String(localized: "When I drag to the screen edge")
        case .shortcutOnly: String(localized: "Only with the keyboard shortcut")
        }
    }
}

enum ShelfEdge: String, CaseIterable, Identifiable {
    case left, right
    var id: String { rawValue }
    var title: String { self == .left ? String(localized: "Left") : String(localized: "Right") }
}

enum ShelfAnchor: String, CaseIterable, Identifiable {
    case top, center, bottom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .top: String(localized: "Top")
        case .center: String(localized: "Center")
        case .bottom: String(localized: "Bottom")
        }
    }
}

enum ShelfSize: String, CaseIterable, Identifiable {
    case compact, regular, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: String(localized: "Compact")
        case .regular: String(localized: "Regular")
        case .large: String(localized: "Large")
        }
    }
    /// Width of one tile, in points.
    var tile: CGFloat {
        switch self {
        case .compact: 72
        case .regular: 92
        case .large: 120
        }
    }
}

/// Light, dark or the system appearance for the shelf and Settings.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: String(localized: "Default")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// What a firm press (Force Touch) on an item does.
enum ForceClickAction: String, CaseIterable, Identifiable {
    case quickLook, selectAll, revealInFinder, pin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .quickLook: String(localized: "Quick Look it, or split a stack")
        case .selectAll: String(localized: "Select everything on the shelf")
        case .revealInFinder: String(localized: "Show it in Finder")
        case .pin: String(localized: "Pin it")
        }
    }
}

/// Extra format offered with dragged image files; the receiving app picks what it prefers.
enum AlternateFormat: String, CaseIterable, Identifiable {
    case none, png, jpeg
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: String(localized: "No alternative")
        case .png: "PNG"
        case .jpeg: "JPEG"
        }
    }
}

/// Key that, held during a drag, keeps the shelf from appearing.
enum SkipKey: String, CaseIterable, Identifiable {
    case function, shift, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .function: String(localized: "fn")
        case .shift: String(localized: "Shift")
        case .none: String(localized: "None")
        }
    }
    var flag: NSEvent.ModifierFlags? {
        switch self {
        case .function: .function
        case .shift: .shift
        case .none: nil
        }
    }
}

/// Typed access to the app's UserDefaults. Views bind with @AppStorage using the same keys.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    enum Key {
        static let appear = "appearMode"
        static let edge = "shelfEdge"
        static let anchor = "shelfAnchor"
        static let size = "shelfSize"
        static let skipKey = "skipKey"
        static let removeOnDragOut = "removeOnDragOut"
        static let stackFiles = "stackFiles"
        static let previews = "showPreviews"
        static let menuBarIcon = "showMenuBarIcon"
        static let ignoredApps = "ignoredApps"
        static let hotkey = "toggleHotkey"
        static let resolveAliases = "resolveAliases"
        static let doubleCopy = "doubleCopyToShelf"
        static let autoHide = "hideWhenNotDragging"
        static let edgeReveal = "revealAtScreenEdge"
        static let appearance = "appearance"
        static let growWithItems = "growWithItems"
        static let forceClick = "forceClickAction"
        static let haptics = "hapticFeedback"
        static let alternateFormat = "alternateImageFormat"
        static let reduceMotion = "reduceMotion"
        static let welcomed = "welcomed"
        static let checkForUpdates = "checkForUpdates"
        static let lastUpdateCheck = "lastUpdateCheck"
    }

    let defaults: UserDefaults
    let changed = PassthroughSubject<Void, Never>()
    private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.appear: AppearMode.dragStart.rawValue,
            Key.edge: ShelfEdge.right.rawValue,
            Key.anchor: ShelfAnchor.center.rawValue,
            Key.size: ShelfSize.regular.rawValue,
            Key.skipKey: SkipKey.function.rawValue,
            Key.removeOnDragOut: true,
            Key.stackFiles: true,
            Key.previews: true,
            Key.menuBarIcon: true,
            Key.ignoredApps: [String](),
            Key.resolveAliases: true,
            Key.doubleCopy: false,
            Key.autoHide: false, // like the reference app: a shelf that holds something stays visible
            Key.edgeReveal: true,
            Key.appearance: AppAppearance.system.rawValue,
            Key.growWithItems: true,
            Key.forceClick: ForceClickAction.quickLook.rawValue,
            Key.haptics: true,
            Key.alternateFormat: AlternateFormat.none.rawValue,
            Key.reduceMotion: false,
            Key.checkForUpdates: false, // Ledge stays offline unless you turn this on
        ])
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.changed.send() }
        }
    }

    private func value<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
        defaults.string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
    }

    var appear: AppearMode { value(Key.appear, .dragStart) }
    var edge: ShelfEdge { value(Key.edge, .right) }
    var anchor: ShelfAnchor { value(Key.anchor, .center) }
    var size: ShelfSize { value(Key.size, .regular) }
    var skipKey: SkipKey { value(Key.skipKey, .function) }
    var resolveAliases: Bool { defaults.bool(forKey: Key.resolveAliases) }
    var doubleCopy: Bool { defaults.bool(forKey: Key.doubleCopy) }
    var autoHide: Bool { defaults.bool(forKey: Key.autoHide) }
    var edgeReveal: Bool { defaults.bool(forKey: Key.edgeReveal) }
    var appearance: AppAppearance { value(Key.appearance, .system) }
    var growWithItems: Bool { defaults.bool(forKey: Key.growWithItems) }
    var forceClick: ForceClickAction { value(Key.forceClick, .quickLook) }
    var haptics: Bool { defaults.bool(forKey: Key.haptics) }
    var alternateFormat: AlternateFormat { value(Key.alternateFormat, .none) }
    var checkForUpdates: Bool { defaults.bool(forKey: Key.checkForUpdates) }
    /// The app's own switch or the system's Reduce Motion.
    var reduceMotion: Bool {
        defaults.bool(forKey: Key.reduceMotion) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// The show/hide shortcut. Never set means the default; an empty value means the user cleared it.
    var hotkey: Hotkey? {
        get {
            guard let data = defaults.data(forKey: Key.hotkey) else { return .defaultToggle }
            return try? JSONDecoder().decode(Hotkey.self, from: data)
        }
        set {
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: Key.hotkey)
        }
    }
    var removeOnDragOut: Bool { defaults.bool(forKey: Key.removeOnDragOut) }
    var stackFiles: Bool { defaults.bool(forKey: Key.stackFiles) }
    var showPreviews: Bool { defaults.bool(forKey: Key.previews) }
    var showMenuBarIcon: Bool { defaults.bool(forKey: Key.menuBarIcon) }

    var ignoredApps: [String] {
        get { defaults.stringArray(forKey: Key.ignoredApps) ?? [] }
        set { defaults.set(newValue, forKey: Key.ignoredApps) }
    }
}
