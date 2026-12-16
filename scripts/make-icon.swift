// Draws the app icon into an .iconset folder.
// Usage: swift scripts/make-icon.swift build/AppIcon.iconset [preview.png]
//
// The artwork is the Kubo logo: a warm, blurred gradient with three white bars.
// It is drawn on a 512 × 512 canvas, the size of the original design, and placed
// on the macOS icon grid (824/1024 body with rounded corners and a soft shadow).
import AppKit
import CoreImage

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: UInt32) -> CIColor {
    CIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
}

/// Blurred ellipses of the gradient: centre, radii (on the 512 canvas, y down), colour, blur.
let blobs: [(CGFloat, CGFloat, CGFloat, CGFloat, UInt32, CGFloat)] = [
    (375.365, 129.016, 582.672, 233.069, 0xFFAB5A, 40),
    (651.367, 129.016, 245.336, 184.002, 0xFF867A, 40),
    (283.363, 349.819, 496.059, 198.424, 0x7FA3CC, 40),
    (56.4284, 497.02, 214.669, 398.67, 0xF2835E, 40),
    (344.698, 582.887, 490.671, 196.269, 0xF0A2B8, 40),
    (436.699, 681.022, 368.003, 147.201, 0xF6D2DC, 38.96),
    (694.3, 711.688, 257.602, 233.069, 0xB17CF0, 38.96),
]
/// The three bars: y and right end of each, from x = 106.2, 44.4 thick with round ends.
let bars: [(CGFloat, CGFloat)] = [(279.804, 214.399), (342.516, 258.801), (405.229, 176.122)]

let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])

/// The logo, full bleed, `px` pixels wide.
func artwork(_ px: Int) -> CGImage {
    let s = CGFloat(px) / 512
    let canvas = CGRect(x: 0, y: 0, width: px, height: px)

    func ellipse(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat, fill: UInt32) -> CIImage {
        let rect = CGRect(x: (cx - rx) * s, y: (512 - cy - ry) * s, width: 2 * rx * s, height: 2 * ry * s)
        let bounds = rect.insetBy(dx: -2, dy: -2).integral
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width), pixelsHigh: Int(bounds.height),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let c = color(fill)
        NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1).setFill()
        NSBezierPath(ovalIn: rect.offsetBy(dx: -bounds.minX, dy: -bounds.minY)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return CIImage(bitmapImageRep: rep)!.transformed(by: CGAffineTransform(translationX: bounds.minX, y: bounds.minY))
    }

    // Each blob blurred, stacked, then the whole group blurred again (as in the design).
    var group = CIImage.empty()
    for (cx, cy, rx, ry, fill, blur) in blobs {
        let blob = ellipse(cx: cx, cy: cy, rx: rx, ry: ry, fill: fill).applyingGaussianBlur(sigma: Double(blur * s))
        group = blob.composited(over: group)
    }
    group = group.applyingGaussianBlur(sigma: Double(92 * s))
    let image = group.composited(over: CIImage(color: color(0xFFD75E)).cropped(to: canvas)).cropped(to: canvas)
    let cg = context.createCGImage(image, from: canvas)!

    // White bars on top.
    let rep = NSBitmapImageRep(cgImage: cg)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setStroke()
    for (y, end) in bars {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 106.199 * s, y: (512 - y) * s))
        path.line(to: NSPoint(x: end * s, y: (512 - y) * s))
        path.lineWidth = 44.3982 * s
        path.lineCapStyle = .round
        path.stroke()
    }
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
