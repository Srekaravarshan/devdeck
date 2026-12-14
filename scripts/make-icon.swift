// Draws DevDeck's app icon: a minimalist dusk landscape (sun, layered hills, a lake, pines).
// Usage: swift scripts/make-icon.swift <out.png>   (1024×1024, macOS icon grid)
// Then: make an AppIcon.iconset (16–512 @1x/@2x with sips -z) and run iconutil -c icns to write Resources/AppIcon.icns.
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.dropFirst().first ?? "icon.png"

func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// macOS icon grid: 824pt tile centred in 1024, continuous-ish corners.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Soft drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.28))
ctx.addPath(shape); ctx.setFillColor(rgb(0xF4D9C6)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()

// Sky: dusk gradient, rose at the top to warm peach at the horizon.
let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [rgb(0xF7C59F), rgb(0xEFA48B), rgb(0xB7798F)] as CFArray,
                     locations: [0, 0.45, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 420), end: CGPoint(x: 0, y: 924), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

// Sun with a faint halo.
let sun = CGPoint(x: 600, y: 600)
for (r, a) in [(150.0, 0.10), (118.0, 0.16)] {
    ctx.setFillColor(rgb(0xFFF1D6, a)); ctx.fillEllipse(in: CGRect(x: sun.x - r, y: sun.y - r, width: r * 2, height: r * 2))
}
ctx.setFillColor(rgb(0xFFF4E0)); ctx.fillEllipse(in: CGRect(x: sun.x - 88, y: sun.y - 88, width: 176, height: 176))

// Layered hills, far (pale) to near (dark), drawn as smooth curves.
func hill(_ color: Int, _ pts: [(CGFloat, CGFloat)], base: CGFloat = 100) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 100, y: base))
    p.addLine(to: CGPoint(x: 100, y: pts[0].1))
    for i in 1..<pts.count {
        let a = pts[i - 1], b = pts[i]
        let mx = (a.0 + b.0) / 2
        p.addCurve(to: CGPoint(x: b.0, y: b.1), control1: CGPoint(x: mx, y: a.1), control2: CGPoint(x: mx, y: b.1))
    }
    p.addLine(to: CGPoint(x: 924, y: base)); p.closeSubpath()
    ctx.addPath(p); ctx.setFillColor(rgb(color)); ctx.fillPath()
}
hill(0xC98E95, [(100, 520), (300, 610), (520, 540), (760, 640), (924, 560)])   // far ridge, dusty rose
hill(0x7E8C7A, [(100, 470), (260, 520), (470, 450), (700, 530), (924, 470)])   // sage
hill(0x4E6B5C, [(100, 400), (330, 460), (560, 390), (780, 440), (924, 400)])   // forest

// Lake band with a soft reflection of the sun.
let lake = CGRect(x: 100, y: 300, width: 824, height: 95)
ctx.setFillColor(rgb(0x8FA6A3)); ctx.fill(lake)
ctx.setFillColor(rgb(0xFFF4E0, 0.55))
for (i, w) in [140.0, 100, 64, 34].enumerated() {
    ctx.fill(CGRect(x: sun.x - w / 2, y: 380 - CGFloat(i) * 20, width: w, height: 6))
}

// Near shore and three pines.
hill(0x2F4A3F, [(100, 330), (300, 305), (520, 345), (740, 300), (924, 320)])
func pine(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: x, y: y + h)); p.addLine(to: CGPoint(x: x - h * 0.28, y: y)); p.addLine(to: CGPoint(x: x + h * 0.28, y: y)); p.closeSubpath()
    ctx.addPath(p); ctx.setFillColor(rgb(0x22382F)); ctx.fillPath()
}
pine(250, 300, 150); pine(305, 300, 105); pine(810, 290, 125)

ctx.restoreGState()

// Thin inner highlight around the tile edge.
ctx.addPath(shape); ctx.setStrokeColor(rgb(0xFFFFFF, 0.18)); ctx.setLineWidth(3); ctx.strokePath()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
