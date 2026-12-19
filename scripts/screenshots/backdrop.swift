import AppKit
// backdrop x y w h seconds dark: a soft gradient window behind the shelf (CG top-left coordinates).
let a = CommandLine.arguments.dropFirst().map { Double($0)! }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let primary = NSScreen.screens.first!.frame.height
let rect = NSRect(x: a[0], y: primary - a[1] - a[3], width: a[2], height: a[3])
let dark = a[5] > 0
let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
window.level = .floating
window.ignoresMouseEvents = true
window.hasShadow = false
let view = NSView(frame: NSRect(origin: .zero, size: rect.size))
view.wantsLayer = true
let g = CAGradientLayer()
g.frame = view.bounds
g.colors = dark ? [NSColor(srgbRed: 0.06, green: 0.10, blue: 0.22, alpha: 1).cgColor, NSColor(srgbRed: 0.10, green: 0.30, blue: 0.38, alpha: 1).cgColor]
                : [NSColor(srgbRed: 0.78, green: 0.88, blue: 1.0, alpha: 1).cgColor, NSColor(srgbRed: 0.80, green: 0.96, blue: 0.93, alpha: 1).cgColor]
g.startPoint = CGPoint(x: 0, y: 1); g.endPoint = CGPoint(x: 1, y: 0)
view.layer!.addSublayer(g)
window.contentView = view
window.orderFrontRegardless()
DispatchQueue.main.asyncAfter(deadline: .now() + a[4]) { exit(0) }
app.run()
