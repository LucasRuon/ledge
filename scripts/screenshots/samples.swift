// samples <folder>: sample photos and a PDF for the website screenshots.
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
func png(_ name: String, _ colors: [NSColor], size: NSSize = NSSize(width: 1200, height: 800), sun: Bool = false) {
    let image = NSImage(size: size, flipped: false) { r in
        NSGradient(colors: colors)!.draw(in: r, angle: -60)
        if sun { NSColor.white.withAlphaComponent(0.85).setFill(); NSBezierPath(ovalIn: NSRect(x: r.width*0.62, y: r.height*0.55, width: 180, height: 180)).fill() }
        NSColor.black.withAlphaComponent(0.18).setFill()
        let hills = NSBezierPath(); hills.move(to: .zero)
        for x in stride(from: 0.0, through: r.width, by: 40) { hills.line(to: NSPoint(x: x, y: 180 + 60*sin(x/140))) }
        hills.line(to: NSPoint(x: r.width, y: 0)); hills.close(); hills.fill()
        return true
    }
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}
png("Beach.png", [.systemTeal, .systemBlue], sun: true)
png("Sunset.png", [.systemOrange, .systemPink, .systemPurple], sun: true)
png("Forest.png", [.systemGreen, .systemTeal])
png("Mountains.png", [.systemIndigo, .systemCyan])
// A one-page PDF with a title and some lines.
let pdfURL = out.appendingPathComponent("Proposal.pdf")
var box = CGRect(x: 0, y: 0, width: 612, height: 792)
let ctx = CGContext(pdfURL as CFURL, mediaBox: &box, nil)!
ctx.beginPDFPage(nil)
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
NSColor.systemBlue.setFill(); NSRect(x: 0, y: 700, width: 612, height: 92).fill()
("Project Proposal" as NSString).draw(at: NSPoint(x: 48, y: 728), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 34), .foregroundColor: NSColor.white])
NSColor.systemGray.withAlphaComponent(0.35).setFill()
for i in 0..<16 { NSRect(x: 48, y: 640 - Double(i) * 34, width: i % 4 == 3 ? 300 : 516, height: 12).fill() }
ctx.endPDFPage(); ctx.closePDF()
