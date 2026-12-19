// Render Ledge's original icon into <dir>/AppIcon.iconset: a glassy tile with two cards resting on a ledge.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    .appendingPathComponent("AppIcon.iconset", isDirectory: true)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [r, g, b, a])!
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let inset = s * 0.1
    let body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = body.width * 0.225
    let tile = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.035, color: color(0, 0, 0, 0.35))
    ctx.addPath(tile); ctx.setFillColor(color(0, 0, 0)); ctx.fillPath()
    ctx.restoreGState()

    // Deep blue-to-teal body
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    let bg = CGGradient(colorsSpace: sRGB, colors: [color(0.16, 0.42, 0.98), color(0.06, 0.74, 0.78)] as CFArray,
                        locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: body.minX, y: body.maxY), end: CGPoint(x: body.maxX, y: body.minY), options: [])
    // Glass sheen on the upper half
    let sheen = CGGradient(colorsSpace: sRGB, colors: [color(1, 1, 1, 0.28), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: body.midX, y: body.maxY), end: CGPoint(x: body.midX, y: body.midY), options: [])
    ctx.restoreGState()

    // Inner edge highlight
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: s * 0.004, dy: s * 0.004), cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.setStrokeColor(color(1, 1, 1, 0.35)); ctx.setLineWidth(s * 0.008); ctx.strokePath()

    // The ledge
    let ledgeY = body.minY + body.height * 0.28
    let ledge = CGRect(x: body.minX + body.width * 0.16, y: ledgeY, width: body.width * 0.68, height: body.height * 0.06)
    ctx.addPath(CGPath(roundedRect: ledge, cornerWidth: ledge.height / 2, cornerHeight: ledge.height / 2, transform: nil))
    ctx.setFillColor(color(1, 1, 1, 0.95)); ctx.fillPath()

    // Two cards resting on it, the back one tilted
    func card(_ rect: CGRect, angle: CGFloat, alpha: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: rect.midX, y: rect.minY)
        ctx.rotate(by: angle)
        let r = CGRect(x: -rect.width / 2, y: 0, width: rect.width, height: rect.height)
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.006), blur: s * 0.02, color: color(0, 0.1, 0.3, 0.35))
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: s * 0.035, cornerHeight: s * 0.035, transform: nil))
        ctx.setFillColor(color(1, 1, 1, alpha)); ctx.fillPath()
        ctx.restoreGState()
    }
    let base = ledge.maxY + s * 0.004
    card(CGRect(x: body.minX + body.width * 0.30, y: base, width: body.width * 0.26, height: body.height * 0.34),
         angle: 0.14, alpha: 0.6)
    card(CGRect(x: body.minX + body.width * 0.46, y: base, width: body.width * 0.28, height: body.height * 0.40),
         angle: -0.04, alpha: 0.97)

    let image = ctx.makeImage()!
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).write(to: out.appendingPathComponent("icon_\(name).png"))
}
print(out.path)
