import AppKit

// Finder uses top-left icon centres. Draw at both standard and Retina scale.
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640 * scale,
        pixelsHigh: 380 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: 640, height: 380)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let bounds = NSRect(origin: .zero, size: bitmap.size)
    let mint = NSColor(srgbRed: 0.72, green: 0.98, blue: 0.85, alpha: 1)
    let ink = NSColor(srgbRed: 0.04, green: 0.18, blue: 0.19, alpha: 1)
    NSGradient(colors: [mint, .white, NSColor(srgbRed: 0.83, green: 0.9, blue: 1, alpha: 1)])!
        .draw(in: bounds, angle: -32)
    for i in 0..<13 {
        let wave = NSBezierPath()
        let y = CGFloat(i * 5)
        wave.move(to: NSPoint(x: 0, y: y))
        wave.curve(to: NSPoint(x: 640, y: 80-y), controlPoint1: NSPoint(x: 220, y: 100-y),
                   controlPoint2: NSPoint(x: 400, y: y-80))
        ink.withAlphaComponent(0.10).setStroke()
        wave.stroke()
    }
    func label(_ text: NSString, y: CGFloat, size: CGFloat, weight: NSFont.Weight) {
        let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                   .foregroundColor: ink]
        text.draw(at: NSPoint(x: (640-text.size(withAttributes: style).width)/2, y: y), withAttributes: style)
    }
    label("Install HyperTray", y: 300, size: 31, weight: .bold)
    label("Drag HyperTray to the Applications folder.", y: 270, size: 16, weight: .medium)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 277, y: 176))
    arrow.line(to: NSPoint(x: 363, y: 176))
    arrow.move(to: NSPoint(x: 344, y: 195))
    arrow.line(to: NSPoint(x: 363, y: 176))
    arrow.line(to: NSPoint(x: 344, y: 157))
    arrow.lineWidth = 6
    arrow.lineJoinStyle = .round
    arrow.lineCapStyle = .round
    NSColor(srgbRed: 0.02, green: 0.56, blue: 0.39, alpha: 1).setStroke()
    arrow.stroke()
    NSGraphicsContext.current = nil
    let suffix = scale == 1 ? ".png" : "@2x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to:
        URL(fileURLWithPath: CommandLine.arguments[1] + suffix))
}
