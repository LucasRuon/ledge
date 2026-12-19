import QuickLookThumbnailing
import SwiftUI

/// UI state the panel shares with its SwiftUI content.
@MainActor
final class ShelfUIState: ObservableObject {
    @Published var dropTargeted = false
    /// A drag is in progress somewhere on screen.
    @Published var externalDrag = false
    @Published var hovered: UUID?
}

struct ShelfView: View {
    @ObservedObject var store: ShelfStore
    @ObservedObject var state: ShelfUIState
    let controller: ShelfController
    @AppStorage(Preferences.Key.size) private var sizeRaw = ShelfSize.regular.rawValue
    @AppStorage(Preferences.Key.previews) private var previews = true
    @AppStorage(Preferences.Key.reduceMotion) private var reduceMotionSetting = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var size: ShelfSize { ShelfSize(rawValue: sizeRaw) ?? .regular }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 8) {
                if store.isEmpty {
                    EmptyDropHint(size: size, targeted: state.dropTargeted)
                } else {
                    if state.externalDrag {
                        DropZone(size: size, targeted: state.dropTargeted)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 6) {
                            ForEach(store.items) { item in
                                ItemTile(item: item, size: size, previews: previews,
                                         selected: store.selection.contains(item.id))
                                    .overlay { TileInteraction(itemID: item.id, controller: controller) }
                                    .overlay(alignment: .topTrailing) {
                                        if state.hovered == item.id {
                                            HoverControls(item: item, store: store, controller: controller)
                                                .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .topTrailing)))
                                        }
                                    }
                                    .help(item.title)
                                    .modifier(TileAccessibility(item: item, store: store, controller: controller,
                                                                selected: store.selection.contains(item.id)))
                                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.never)
                    Footer(store: store, controller: controller)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassEffect(state.dropTargeted ? .regular.tint(.accentColor.opacity(0.3)) : .regular,
                         in: .rect(cornerRadius: 24))
            .scaleEffect(state.dropTargeted ? 1.03 : 1)
            .animation(.spring(duration: 0.3), value: state.dropTargeted)
            .animation(.spring(duration: 0.35), value: store.items)
            .animation(.spring(duration: 0.3), value: state.externalDrag)
            .animation(.easeOut(duration: 0.15), value: state.hovered)
        }
        .padding(6) // room for the glass edge highlight
        .transaction {
            // Also stop inner .animation(_:value:) modifiers from putting motion back.
            if reduceMotionSetting || systemReduceMotion { $0.animation = nil; $0.disablesAnimations = true }
        }
    }
}

private struct EmptyDropHint: View {
    let size: ShelfSize
    let targeted: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: size.tile * 0.32, weight: .medium))
                .symbolEffect(.bounce, value: targeted)
            Text("Drop here")
                .font(.caption.weight(.medium))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Extra landing spot shown on top of a non-empty shelf while something is being dragged.
private struct DropZone: View {
    let size: ShelfSize
    let targeted: Bool

    var body: some View {
        Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
            .font(.system(size: size.tile * 0.26, weight: .medium))
            .symbolEffect(.bounce, value: targeted)
            .foregroundStyle(targeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .frame(maxWidth: .infinity)
            .frame(height: size.tile * 0.7)
            .background {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(.secondary.opacity(0.6))
            }
            .accessibilityLabel(Text("Drop here"))
    }
}

/// Small glass buttons on the hovered item: remove, preview (or split a stack), pin.
private struct HoverControls: View {
    let item: ShelfItem
    @ObservedObject var store: ShelfStore
    let controller: ShelfController

    var body: some View {
        VStack(spacing: 3) {
            control("xmark", help: String(localized: "Remove")) { store.remove([item.id]) }
            if item.isStack {
                control("square.split.2x1", help: String(localized: "Split Stack")) { store.split(item.id) }
            } else {
                control("eye", help: String(localized: "Quick Look")) { controller.quickLook(item.id) }
            }
            control(item.pinned ? "pin.slash" : "pin", help: item.pinned ? String(localized: "Unpin") : String(localized: "Pin")) {
                store.togglePin([item.id])
            }
        }
        .padding(2)
    }

    private func control(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .help(help)
        .accessibilityLabel(Text(help))
    }
}

private struct Footer: View {
    @ObservedObject var store: ShelfStore
    let controller: ShelfController

    var body: some View {
        HStack(spacing: 4) {
            Button { controller.removeAllFromFooter() } label: {
                Image(systemName: "xmark")
                    .frame(width: 22, height: 22)
            }
            .help(String(localized: "Remove all (pinned items stay). ⌘Z brings them back."))
            .accessibilityLabel(Text("Remove All"))

            Spacer(minLength: 0)
            Text(verbatim: "\(store.items.count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(String(format: String(localized: "%lld items"), store.items.count)))
            Spacer(minLength: 0)

            Button { controller.showMainMenu() } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 22, height: 22)
            }
            .help(String(localized: "More"))
            .accessibilityLabel(Text("More"))
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .labelStyle(.iconOnly)
    }
}

/// VoiceOver: one element per item, named by what it is, with the hover buttons and menu as actions.
private struct TileAccessibility: ViewModifier {
    let item: ShelfItem
    @ObservedObject var store: ShelfStore
    let controller: ShelfController
    let selected: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(item.accessibilityDescription))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint(Text("Drag it out, or use the actions to open, preview or remove it."))
            .accessibilityAction { controller.open([item.id]) }
            .accessibilityActions {
                Button(String(localized: "Open")) { controller.open([item.id]) }
                Button(String(localized: "Quick Look")) { controller.quickLook(item.id) }
                if !item.fileURLs.isEmpty {
                    Button(String(localized: "Show in Finder")) { controller.reveal([item.id]) }
                }
                Button(String(localized: "Copy")) { controller.copy([item.id]) }
                Button(item.pinned ? String(localized: "Unpin") : String(localized: "Pin")) { store.togglePin([item.id]) }
                if item.isStack {
                    Button(String(localized: "Split Stack")) { store.split(item.id) }
                }
                Button(String(localized: "Remove")) { store.remove([item.id]) }
            }
    }
}

struct ItemTile: View {
    let item: ShelfItem
    let size: ShelfSize
    let previews: Bool
    let selected: Bool

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                ItemThumbnail(item: item, side: size.tile - 20, previews: previews)
                    .opacity(item.isMissing ? 0.4 : 1)
                if item.isStack, case .files(let refs) = item.content {
                    Text(verbatim: "\(refs.count)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.tint, in: .capsule)
                        .foregroundStyle(.white)
                        .offset(x: 4, y: -4)
                }
                if item.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9, weight: .bold))
                        .padding(4)
                        .glassEffect(.regular, in: .circle)
                        .offset(x: 4, y: size.tile - 30)
                }
            }
            Text(item.isMissing ? String(localized: "Moved to Trash") : item.title)
                .font(.system(size: size == .compact ? 9 : 10))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .foregroundStyle(item.isMissing ? .secondary : .primary)
                .frame(maxWidth: .infinity)
        }
        .padding(6)
        .frame(height: size.tile + 22)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 14).fill(.clear)
                    .glassEffect(.regular.tint(.accentColor.opacity(0.35)), in: .rect(cornerRadius: 14))
            }
        }
        .contentShape(.rect)
    }
}

/// Quick Look thumbnail for files, or a symbol for text and links.
struct ItemThumbnail: View {
    let item: ShelfItem
    let side: CGFloat
    let previews: Bool
    @State private var images: [NSImage] = []

    var body: some View {
        Group {
            switch item.content {
            case .files:
                ZStack {
                    ForEach(Array(images.prefix(3).enumerated().reversed()), id: \.offset) { index, image in
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: side, height: side)
                            .rotationEffect(.degrees(Double(index) * (item.isStack ? -7 : 0)))
                            .offset(x: CGFloat(index) * 3, y: CGFloat(index) * -2)
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                    }
                }
            case .text(let text):
                Text(text)
                    .font(.system(size: max(7, side * 0.11), design: .monospaced))
                    .lineLimit(5)
                    .padding(6)
                    .frame(width: side, height: side, alignment: .topLeading)
                    .glassEffect(.regular.tint(.yellow.opacity(0.15)), in: .rect(cornerRadius: 10))
            case .link:
                Image(systemName: "link")
                    .font(.system(size: side * 0.36, weight: .semibold))
                    .frame(width: side, height: side)
                    .glassEffect(.regular.tint(.blue.opacity(0.2)), in: .rect(cornerRadius: 10))
            }
        }
        .frame(width: side, height: side)
        .task(id: "\(item.id)-\(previews)-\(side)") { images = await Thumbnails.images(for: item, side: side, previews: previews) }
    }
}

@MainActor
enum Thumbnails {
    private static var cache: [String: NSImage] = [:]

    static func images(for item: ShelfItem, side: CGFloat, previews: Bool) async -> [NSImage] {
        var result: [NSImage] = []
        for url in item.fileURLs.prefix(3) {
            result.append(await image(for: url, side: side, previews: previews))
        }
        return result
    }

    static func image(for url: URL, side: CGFloat, previews: Bool) async -> NSImage {
        let key = "\(url.path)|\(Int(side))|\(previews)"
        if let cached = cache[key] { return cached }
        var image = NSWorkspace.shared.icon(forFile: url.path)
        if previews {
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: side, height: side),
                                                       scale: scale, representationTypes: .thumbnail)
            if let thumb = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                image = thumb.nsImage
            }
        }
        cache[key] = image
        return image
    }
}
