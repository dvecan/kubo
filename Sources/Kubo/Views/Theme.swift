import AppKit
import SwiftUI

// Neutral palette: black for actions (white in dark mode), greys for text, and one colour
// per project for its icon. Text pairs keep WCAG AA (4.5:1); icons keep 3:1.

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

extension Color {
    init(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor.isDark(appearance) ? NSColor(hex: dark, alpha: darkAlpha) : NSColor(hex: light, alpha: lightAlpha)
        })
    }

    init(hex: UInt32, alpha: CGFloat = 1) { self.init(nsColor: NSColor(hex: hex, alpha: alpha)) }
}

enum Palette {
    /// Panel background. In dark mode it is always this solid black, the same as the tab;
    /// in light mode it is only used when transparency is reduced.
    static let panel = Color(light: 0xF5F5F7, dark: 0x121418)

    static let textPrimary = Color(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let textSecondary = Color(light: 0x6E6E73, dark: 0x98989D)
    static let textTertiary = Color(light: 0x6E6E73, dark: 0x8E8E93)

    /// Grouped rows and fields on top of the panel.
    static let card = Color(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.72, darkAlpha: 0.07)
    static let cardHover = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.08)
    static let control = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.08)
    static let controlSelected = Color(light: 0xFFFFFF, dark: 0x636366)
    static let separator = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.10)
    static let hairline = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.14)

    static let accent = Color(light: 0x111111, dark: 0xF5F5F7)
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x111111)
    static let accentBg = Color(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.12)
    static let accentText = accent
    /// Switches: macOS draws their knob white, so in dark mode the track is a mid grey.
    static let switchOn = Color(light: 0x111111, dark: 0x636366)
    /// Today in the week strip, like a calendar.
    static let today = Color(light: 0xDC2626, dark: 0xF87171)

    /// Project icon colours: (light panel, dark panel and tabs).
    static let projectColors: [(light: UInt32, dark: UInt32)] = [
        (0xEA580C, 0xFB923C), (0x16A34A, 0x4ADE80), (0xDC2626, 0xF87171), (0xC026D3, 0xE879F9),
        (0xCA8A04, 0xFACC15), (0x7C3AED, 0xA78BFA), (0x2563EB, 0x60A5FA), (0x059669, 0x34D399),
    ]

    static let success = Color(light: 0x248A3D, dark: 0x30D158)
    static let recording = Color(light: 0xD70015, dark: 0xFF453A)

    // The tab is always black, with a white logo.
    static let tabBg = Color(hex: 0x000000)
    static let tabFg = Color(hex: 0xF9F9F9)
    static let tabBadge = Color(hex: 0xFFFFFF)
    /// "Deshacer" on the undo toast, which is dark in light mode and light in dark mode (both AA).
    static let toastAction = Color(light: 0x7885FF, dark: 0x4652D6)
    static let tabBadgeText = Color(hex: 0x000000)
}

extension Priority {
    var color: Color {
        switch self {
        case .high: Color(light: 0xE0291F, dark: 0xFF453A)
        case .medium: Color(light: 0xD9730D, dark: 0xFF9F0A)
        case .low: Color(light: 0x0A6CDB, dark: 0x0A84FF)
        case .none: Color(light: 0x8E8E93, dark: 0x8E8E93)
        }
    }
}

extension Project {
    /// The chosen colour, or one picked from the id: the same every launch, whatever the order of the projects.
    var paletteIndex: Int {
        if let colorIndex, Palette.projectColors.indices.contains(colorIndex) { return colorIndex }
        return Int(id.uuid.0) % Palette.projectColors.count
    }
    private var colorPair: (light: UInt32, dark: UInt32) { Palette.projectColors[paletteIndex] }
    var color: Color { Color(light: colorPair.light, dark: colorPair.dark) }
    /// On the black tabs.
    var tabColor: Color { Color(hex: colorPair.dark) }
}

/// A project's line icon in its colour; `nil` for tasks without a project.
struct ProjectIcon: View {
    let project: Project?
    var size: CGFloat = 12
    var body: some View {
        Image(systemName: project?.symbol ?? "tray")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(project?.color ?? Palette.textSecondary)
            .accessibilityHidden(true)
    }
}

extension Font {
    static let wHeadline = Font.system(size: 16, weight: .semibold)
    static let wBody = Font.system(size: 14)
    static let wBodyMedium = Font.system(size: 14, weight: .medium)
    static let wCaption = Font.system(size: 12)
    static let wCaptionStrong = Font.system(size: 12, weight: .semibold)
    static let wDay = Font.system(size: 16, weight: .regular)
}

/// Shared motion. Everything falls back to a short fade with "Reduce motion" on.
enum Motion {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static var spring: Animation { reduce ? .easeInOut(duration: 0.18) : .spring(response: 0.38, dampingFraction: 0.86) }
    static var snappy: Animation { reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 0.82) }
    static var hover: Animation { .easeOut(duration: 0.14) }


    static func slide(_ edge: Edge) -> AnyTransition {
        reduce ? .opacity : .move(edge: edge).combined(with: .opacity)
    }
}

/// Tab and panel outline: a rounded card attached to a screen edge, with concave
/// flares where it meets the edge.
struct NotchShape: Shape {
    var edge: ScreenEdge
    var radius: CGFloat
    var flare: CGFloat
    /// Leave out the side along the screen edge, for strokes that must not show there.
    var open = false

    func path(in rect: CGRect) -> Path {
        // Drawn with the wall on the right, then mirrored or transposed.
        let vertical = edge != .bottom
        let w = vertical ? rect.width : rect.height
        let h = vertical ? rect.height : rect.width
        let R = max(0, min(flare, h / 4))
        let r = max(0, min(radius, w / 2, (h - 2 * R) / 2))
        let k: CGFloat = 0.5523

        var p = Path()
        p.move(to: CGPoint(x: w, y: 0))
        p.addCurve(to: CGPoint(x: w - R, y: R),
                   control1: CGPoint(x: w, y: k * R),
                   control2: CGPoint(x: w - R + k * R, y: R))
        p.addArc(tangent1End: CGPoint(x: 0, y: R), tangent2End: CGPoint(x: 0, y: h - R), radius: r)
        p.addArc(tangent1End: CGPoint(x: 0, y: h - R), tangent2End: CGPoint(x: w, y: h - R), radius: r)
        p.addLine(to: CGPoint(x: w - R, y: h - R))
        p.addCurve(to: CGPoint(x: w, y: h),
                   control1: CGPoint(x: w - R + k * R, y: h - R),
                   control2: CGPoint(x: w, y: h - k * R))
        if !open { p.closeSubpath() }

        let t: CGAffineTransform
        switch edge {
        case .right: t = .identity
        case .left: t = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
        case .bottom: t = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        }
        return p.applying(t).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Wraps children onto new lines when they do not fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (i, point) in result.points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                              proposal: ProposedViewSize(result.sizes[i]))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (points: [CGPoint], sizes: [CGSize], size: CGSize) {
        var points: [CGPoint] = [], sizes: [CGSize] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            // Wider than a whole line: give it the line, so it truncates instead of spilling out.
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            sizes.append(size)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return (points, sizes, CGSize(width: maxX, height: y + lineHeight))
    }
}
