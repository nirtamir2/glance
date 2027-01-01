// Finder supplies the two live icons and their localized labels.
import AppKit

let canvas = NSRect(x: 0, y: 0, width: 600, height: 414)
let image = NSImage(size: canvas.size)
func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16)/255, green: CGFloat(hex >> 8 & 255)/255,
            blue: CGFloat(hex & 255)/255, alpha: alpha)
}
func label(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, ink: Int) {
    let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                               .foregroundColor: color(ink)]
    text.draw(at: NSPoint(x: (600 - text.size(withAttributes: style).width)/2, y: y + 54), withAttributes: style)
}
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600*scale, pixelsHigh: 414*scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = canvas.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGradient(colors: [color(0xd8d6ff),color(0xececff),color(0xfbfaff)])!.draw(in: canvas, angle: 90)
    // A pair of soft waveforms echoes the captions icon.
    for side in [0, 1] {
        for i in 0..<24 {
            let wave = NSBezierPath()
            let t = CGFloat(i)/23
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: side == 0 ? x : 600-x, y: y + 54)
            }
            wave.move(to: point(-10, 36 + 62*t))
            wave.curve(to: point(294, -5), controlPoint1: point(116, -14 + 92*t),
                       controlPoint2: point(160, 108 - 105*t))
            color(0x8d85e8,0.13 + t*0.16).setStroke()
            wave.lineWidth = 0.65
            wave.stroke()
        }
    }
    label("Install Glance", y: 288, size: 28, weight: .semibold, ink: 0x18162e)
    label("Drag Glance to Applications, then open it there.", y: 259, size: 15, weight: .regular, ink: 0x504c6b)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 256, y: 234))
    arrow.line(to: NSPoint(x: 343, y: 234))
    arrow.move(to: NSPoint(x: 328, y: 249))
    arrow.line(to: NSPoint(x: 343, y: 234))
    arrow.line(to: NSPoint(x: 328, y: 219))
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    color(0x7768d6).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    image.addRepresentation(bitmap)
}
try image.tiffRepresentation!.write(to: URL(fileURLWithPath: "build/installer.tiff"))
