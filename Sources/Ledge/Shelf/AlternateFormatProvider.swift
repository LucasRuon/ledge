import AppKit
import UniformTypeIdentifiers

/// Offers a dragged image file in an extra format (PNG or JPEG) next to the file itself.
/// The conversion runs only if the receiving app asks for that type.
final class AlternateFormatProvider: NSObject, NSPasteboardItemDataProvider {
    let url: URL
    let format: AlternateFormat

    init(url: URL, format: AlternateFormat) {
        self.url = url
        self.format = format
    }

    var type: NSPasteboard.PasteboardType {
        format == .jpeg ? NSPasteboard.PasteboardType(UTType.jpeg.identifier) : .png
    }

    /// An item carrying the file URL plus the promised converted data, or nil when it does not apply.
    static func item(for url: URL, format: AlternateFormat) -> NSPasteboardItem? {
        guard format != .none,
              let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else { return nil }
        // Already in the requested format: the file is enough.
        if (format == .png && type.conforms(to: .png)) || (format == .jpeg && type.conforms(to: .jpeg)) { return nil }
        let provider = AlternateFormatProvider(url: url, format: format)
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setDataProvider(provider, forTypes: [provider.type])
        objc_setAssociatedObject(item, &providerKey, provider, .OBJC_ASSOCIATION_RETAIN) // keep it alive
        return item
    }

    func convertedData() -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Full size, with the EXIF orientation applied so photos are not rotated in the copy.
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let side = max(props?[kCGImagePropertyPixelWidth] as? Int ?? 0, props?[kCGImagePropertyPixelHeight] as? Int ?? 0)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(side, 1),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        return format == .jpeg ? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
                               : rep.representation(using: .png, properties: [:])
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        if let data = convertedData() { item.setData(data, forType: type) }
    }
}

private nonisolated(unsafe) var providerKey: UInt8 = 0
