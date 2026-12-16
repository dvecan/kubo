// Draws the app icon into an .iconset folder.
// Usage: swift scripts/make-icon.swift build/AppIcon.iconset [preview.png]
//
// The artwork is assets/logo.svg, the 512 × 512 logo exported from the design,
// placed on the macOS icon grid (824/1024 body with rounded corners and a soft shadow).
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let logoURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../assets/logo.svg")
guard let logo = NSImage(contentsOf: logoURL) else { fatalError("Cannot read \(logoURL.path)") }

/// The logo, full bleed, `px` pixels wide, drawn from the vector each time so every size stays sharp.
func artwork(_ px: Int) -> CGImage {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    logo.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

/// The logo on the macOS icon grid.
func render(_ px: Int) -> Data {
    let size = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = size * 100 / 1024
    let body = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = body.width * 0.225
    let outline = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

    if px >= 64 {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = size * 12 / 1024
        shadow.shadowOffset = NSSize(width: 0, height: -size * 6 / 1024)
        shadow.set()
        NSColor.black.setFill()
        outline.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    NSGraphicsContext.saveGraphicsState()
    outline.addClip()
    NSImage(cgImage: artwork(Int(body.width.rounded(.up))), size: body.size).draw(in: body)
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try render(base * scale).write(to: out.appendingPathComponent(name))
    }
}

// Optional full-bleed preview, to compare with the original design.
if CommandLine.arguments.count > 2 {
    let rep = NSBitmapImageRep(cgImage: artwork(512))
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
