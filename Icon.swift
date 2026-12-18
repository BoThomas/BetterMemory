import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(_ size: Int) throws -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    func panel(_ r: NSRect, _ radius: CGFloat, _ from: Int, _ to: Int) {
        let path = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -12), blur: 20, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        color(to).setFill()
        path.fill()
        cg.restoreGState()
        NSGradient(starting: color(from), ending: color(to))!.draw(in: path, angle: -65)
        NSColor.white.withAlphaComponent(0.18).setStroke()
        path.lineWidth = 4
        path.stroke()
    }
    panel(NSMakeRect(88, 88, 848, 848), 194, 0x454161, 0x151426)
    cg.translateBy(x: 512, y: 512)
    cg.rotate(by: 0.21)
    panel(NSMakeRect(-300, -168, 572, 414), 68, 0xFF8D79, 0xC64976)
    cg.rotate(by: -0.32)
    panel(NSMakeRect(-268, -224, 564, 404), 62, 0xFFDF83, 0xF47D48)
    let play = NSBezierPath()
    play.move(to: NSMakePoint(-49, 73))
    play.line(to: NSMakePoint(116, -23))
    play.line(to: NSMakePoint(-49, -119))
    play.close()
    play.lineWidth = 32
    play.lineJoinStyle = .round
    color(0xFFF9E6).set()
    play.fill()
    play.stroke()
    return bitmap.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try draw(base * scale).write(to: URL(fileURLWithPath: ".build/AppIcon.iconset/" + name))
    }
}
