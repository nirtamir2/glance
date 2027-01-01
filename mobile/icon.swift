import AppKit

let icon = NSImage(data: try Data(contentsOf: URL(fileURLWithPath: "site/glance.svg")))!
for (name, side) in [("Icon@2x", 120), ("Icon@3x", 180), ("glance", 192)] {
    let android = name == "glance"
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = CGRect(x: 0, y: 0, width: side, height: side)
    if !android {
        NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.16, alpha: 1).setFill()
        rect.fill()
    }
    let inset = android ? 0 : CGFloat(side) * -0.095
    icon.draw(in: rect.insetBy(dx: inset, dy: inset))
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to:
        URL(fileURLWithPath: "build/mobile/\(name).png"))
}
