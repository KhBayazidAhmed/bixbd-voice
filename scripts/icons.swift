import AppKit

// Package the full-bleed artwork for Finder and for the much smaller status item.
let art = NSImage(contentsOfFile: "assets/Voice.png")!
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let set = URL(fileURLWithPath: ".build/Voice.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
func write(_ url: URL, pixels: Int, menu: Bool) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let side = CGFloat(pixels)
    let canvas = NSRect(x: 0, y: 0, width: side, height: side)
    let margin = menu ? 0 : (side * 100 / 1024).rounded()
    let rect = canvas.insetBy(dx: margin, dy: margin)
    let radius = rect.width * 0.225
    let mask = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    if !menu {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowOffset = NSSize(width: 0, height: -side * 0.016)
        shadow.shadowBlurRadius = side * 0.026
        shadow.set()
        NSColor.white.setFill()
        mask.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    mask.addClip()
    art.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
for scale in [1, 2] {
    let suffix = scale == 1 ? ".png" : "@2x.png"
    try write(output.appendingPathComponent("VoiceStatus" + suffix), pixels: 18 * scale, menu: true)
    for size in [16, 32, 128, 256, 512] {
        let name = "icon_\(size)x\(size)" + suffix
        try write(set.appendingPathComponent(name), pixels: size * scale, menu: false)
    }
}
