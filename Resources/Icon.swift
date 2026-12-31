import AppKit

// Render the same terminal and scope mark at each native Dock resolution.
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let ctx = NSGraphicsContext.current!.cgContext
        let unit = CGFloat(pixels) / 100
        ctx.scaleBy(x: unit, y: unit)
        let tile = NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: 84, height: 84), xRadius: 20, yRadius: 20)
        NSGradient(starting: NSColor(srgbRed: 0.09, green: 0.30, blue: 0.34, alpha: 1),
                   ending: NSColor(srgbRed: 0.025, green: 0.09, blue: 0.16, alpha: 1))!.draw(in: tile, angle: -70)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(5)
        let mint = NSColor(srgbRed: 0.31, green: 0.95, blue: 0.76, alpha: 1)
        mint.setStroke()
        ctx.addArc(center: CGPoint(x: 50, y: 50), radius: 28, startAngle: 0.95, endAngle: 6.55, clockwise: false)
        ctx.strokePath()
        mint.setFill()
        ctx.fillEllipse(in: CGRect(x: 68, y: 62, width: 10, height: 10))
        NSColor.white.setStroke()
        ctx.setLineWidth(5.5)
        ctx.strokeLineSegments(between: [CGPoint(x: 36, y: 59), CGPoint(x: 46, y: 50),
             CGPoint(x: 46, y: 50), CGPoint(x: 36, y: 41), CGPoint(x: 51, y: 41), CGPoint(x: 63, y: 41)])
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "")
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/DevScope.iconset/\(name).png"))
    }
}
