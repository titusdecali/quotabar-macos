import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let image = NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
    let tile = NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864), xRadius: 192, yRadius: 192)
    NSGradient(starting: NSColor(srgbRed: 0.23, green: 0.26, blue: 0.42, alpha: 1),
               ending: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.20, alpha: 1))?.draw(in: tile, angle: -60)
    let marks: [(CGFloat, CGFloat, NSColor)] = [
        (670, 514, NSColor(srgbRed: 0.68, green: 0.70, blue: 1.00, alpha: 1)),
        (478, 321, NSColor(srgbRed: 0.46, green: 0.86, blue: 0.88, alpha: 1)),
        (286, 128, NSColor(srgbRed: 1.00, green: 0.74, blue: 0.50, alpha: 1)),
    ]
    for (y, length, tint) in marks {
        let track = NSRect(x: 253, y: y, width: 518, height: 72)
        NSColor.white.withAlphaComponent(0.15).setFill()
        NSBezierPath(roundedRect: track, xRadius: 36, yRadius: 36).fill()
        tint.setFill()
        NSBezierPath(roundedRect: NSRect(x: 253, y: y, width: length, height: 72),
                     xRadius: 36, yRadius: 36).fill()
    }
    return true
}
let artwork = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
        context.interpolationQuality = .high
        context.draw(artwork, in: CGRect(x: 0, y: 0, width: size, height: size))
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!
            .write(to: directory.appending(path: "icon_\(base)x\(base)\(suffix).png"))
    }
}
