import AppKit
import SwiftUI

// Kubo palette, from the logo: brown #412116, yellow #FDBE00 and light yellow #FFD75E. Kubo is dark only:
// a brown panel, the same as the tab, yellow for actions, and one colour per project for its icon.
// Text pairs keep WCAG AA (4.5:1); icons keep 3:1.

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32, alpha: CGFloat = 1) { self.init(nsColor: NSColor(hex: hex, alpha: alpha)) }
}

enum Palette {
    /// Panel background: the tab's brown, so the tab grows into the panel without a colour change.
    static let panel = tabBg

    static let textPrimary = Color(hex: 0xFFF6E0)
    static let textSecondary = Color(hex: 0xC9B9A9)
    static let textTertiary = Color(hex: 0xC9B9A9)

    /// Grouped rows and fields on top of the panel.
    static let card = Color(hex: 0xFFFFFF, alpha: 0.07)
    static let cardHover = Color(hex: 0xFFFFFF, alpha: 0.08)
    static let control = Color(hex: 0xFFFFFF, alpha: 0.08)
    static let controlSelected = Color(hex: 0x636366)
    static let separator = Color(hex: 0xFFFFFF, alpha: 0.10)
    static let hairline = Color(hex: 0xFFFFFF, alpha: 0.14)

    static let accent = Color(hex: 0xFDBE00)
    static let onAccent = Color(hex: 0x412116)
    static let accentBg = Color(hex: 0xFDBE00, alpha: 0.16)
    static let accentText = accent
    /// Switches: macOS draws their knob white, so the track is a darker yellow.
    static let switchOn = Color(hex: 0xB98A00)
    /// Today in the week strip, in the accent colour.
    static let today = accent
    /// The day number on today's selected circle.
    static let onToday = onAccent

    /// Project icon colours, on the panel and on the tabs.
    static let projectColors: [UInt32] = [
        0xFB923C, 0x4ADE80, 0xF87171, 0xE879F9,
        0xFACC15, 0xA78BFA, 0x60A5FA, 0x34D399,
    ]

    static let success = Color(hex: 0x30D158)
    static let recording = Color(hex: 0xFF8A80)

    // The tab is always the logo's brown, with everything on it in the count's yellow.
    static let tabBg = Color(hex: 0x412116)
    static let tabFg = tabBadge  // logo, names and icons in the count's yellow
    static let tabBadge = Color(hex: 0xFDBE00)
    static let tabBadgeText = Color(hex: 0x412116)
}

extension Priority {
    var color: Color {
        switch self {
        case .high: Color(hex: 0xFF8A80)
        case .medium: Color(hex: 0xFF9F0A)
        case .low: Color(hex: 0x5AA9FF)
        case .none: Color(hex: 0xA8A8AD)
        }
    }
}

extension Project {
    /// The chosen colour, or one picked from the id: the same every launch, whatever the order of the projects.
    var paletteIndex: Int {
        if let colorIndex, Palette.projectColors.indices.contains(colorIndex) { return colorIndex }
        return Int(id.uuid.0) % Palette.projectColors.count
    }
    var color: Color { Color(hex: Palette.projectColors[paletteIndex]) }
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
    /// Panel text size relative to the original design.
    static let textScale: CGFloat = 1.1

    static let wHeadline = Font.system(size: 16 * textScale, weight: .semibold)
    static let wBody = Font.system(size: 14 * textScale)
    static let wBodyMedium = Font.system(size: 14 * textScale, weight: .medium)
    static let wCaption = Font.system(size: 12 * textScale)
    static let wCaptionStrong = Font.system(size: 12 * textScale, weight: .semibold)
    static let wDay = Font.system(size: 16 * textScale, weight: .regular)
}

/// Shared motion. Everything falls back to a short fade with "Reduce motion" on.
enum Motion {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static var spring: Animation? { byKey ? nil : reduce ? .easeInOut(duration: 0.18) : .spring(response: 0.38, dampingFraction: 0.86) }
    static var snappy: Animation? { byKey ? nil : reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 0.82) }

    /// Changes made from the keyboard (shortcuts, Esc, Return, typing) happen at once: they are repeated
    /// many times a day, and an animation would only make them feel slow.
    private static var byKey: Bool { NSApp.currentEvent?.type == .keyDown }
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
