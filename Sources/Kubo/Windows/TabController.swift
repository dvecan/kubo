import AppKit
import SwiftUI

enum ScreenEdge: String, Codable {
    case left, right, bottom
}

@MainActor
final class TabModel: ObservableObject {
    /// The tab's rectangle inside the window (top-left origin).
    @Published var tabRect: CGRect = .zero
    /// The screen edge as a "drop" the tab can merge with, inside the window. `nil` when far away.
    @Published var wallRect: CGRect?
    /// Where the liquid is drawn, inside the window: the window itself at rest, a box around the tab while it moves.
    @Published var gooRect: CGRect = .zero
    @Published var hovering = false
    @Published var badge = 0
    /// The pointer is over the plus.
    @Published var plusHovered = false
    /// Mouse button down on the tab: its face dims at once, before any click or drag.
    @Published var pressed = false
    /// The edge the tab rests on (or is pulled towards).
    @Published var edge: ScreenEdge = .right
    /// Drawn as liquid while dragged and until it settles; otherwise as a crisp outline.
    @Published var liquid = false  // only while dragged: once let go the tab is always crisp
    /// Size of the crisp outline's curves along the edge: full on the edge, smaller while a released tab flies to it.
    @Published var flare: CGFloat = TabController.flare
    /// False while a released tab flies to its edge: drawn as the rounded tab it was while dragged.
    @Published var landed = true
    /// Debug only: draw the liquid version even at rest, to compare both.
    var forceLiquid = false
}

/// The collapsed entry point: a brown tab attached to a screen edge.
///
/// The tab moves with spring physics. While it is dragged it follows the pointer with a
/// little inertia and stretches with speed; near an edge, tab and edge are drawn as two
/// drops of liquid that merge (a "gooey" blur-and-threshold effect), and when released it
/// wobbles into place.
@MainActor
final class TabController {
    static let thickness: CGFloat = 42
    static let length: CGFloat = 132
    static let hoverGrowth: CGFloat = 0
    nonisolated static let cornerRadius: CGFloat = 16
    /// Concave curves where the resting tab meets the edge; sized like the liquid version's.
    nonisolated static let flare: CGFloat = 12

    /// The outline of a resting tab: its rectangle plus the curves along the edge.
    nonisolated static func outline(of tab: CGRect, edge: ScreenEdge) -> CGRect {
        edge == .bottom ? tab.insetBy(dx: -flare, dy: 0) : tab.insetBy(dx: 0, dy: -flare)
    }
    /// Distance from an edge at which the edge starts to pull the tab in.
    static let magnetRange: CGFloat = 90
    /// Room around the tab for the blur of the liquid effect.
    static let margin: CGFloat = 40

    let model = TabModel()
    var onClick: () -> Void = {}
    /// A click on the plus: a new task for today.
    var onPlus: () -> Void = {}

    /// Centre of the plus inside `rect` (top-left origin), from TabFace's paddings.
    nonisolated static func plusCenter(in rect: CGRect, edge: ScreenEdge) -> CGPoint {
        switch edge {
        case .right: return CGPoint(x: rect.minX + 10 + 9, y: rect.minY + 16 + 5)
        case .left: return CGPoint(x: rect.minX + 14 + 9, y: rect.minY + 16 + 5)
        case .bottom: return CGPoint(x: rect.maxX - 16 - 5, y: rect.minY + 10 + 9)
        }
    }
    /// True when a drag starts, false when the tab is let go.
    var onDragChanged: (Bool) -> Void = { _ in }

    private let window: NSPanel
    private(set) var edge: ScreenEdge
    /// Position along the edge, 0…1.
    private var position: CGFloat
    /// The display the tab sits on; if it is not connected, the first screen.
    private var screenID: CGDirectDisplayID?
    /// Room the project tabs need after this one. The tab moves back along the edge to leave it,
    /// so it always comes first; `position` keeps where the user left it.
    var trailingRoom: CGFloat = 0 { didSet { if trailingRoom != oldValue { roomChanged() } } }
    /// Room the pomodoro tab needs before this one: on its left at the bottom, above it on the sides.
    var leadingRoom: CGFloat = 0 { didSet { if leadingRoom != oldValue { roomChanged() } } }

    private func roomChanged() {
        guard !dragging, window.isVisible else { return }
        setRestingTarget()
        stiffness = 600
        dampingRatio = 0.9
        startTimer()
    }

    // Spring state, in screen coordinates.
    private var center = CGPoint.zero
    private var velocity = CGVector.zero
    private var size = CGSize.zero
    private var target = CGPoint.zero
    private var targetSize = CGSize.zero
    private var stiffness: CGFloat = 600
    private var dampingRatio: CGFloat = 0.6
    private var wall: ScreenEdge?

    private var dragging = false
    /// The released tab has reached its edge.
    private var touched = true
    private var grabOffset = CGPoint.zero
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()

    init() {
        let defaults = UserDefaults.standard
        edge = ScreenEdge(rawValue: defaults.string(forKey: "tab.edge") ?? "") ?? .right
        position = defaults.object(forKey: "tab.position") as? CGFloat ?? 0.5
        screenID = (defaults.object(forKey: "tab.screen") as? NSNumber)?.uint32Value

        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        window.isFloatingPanel = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovable = false

        let container = TabDragView()
        let host = NSHostingView(rootView: EdgeTabView(model: model))
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        container.controller = self
        window.contentView = container

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settleImmediately() }
        }
    }

    var screen: NSScreen { NSScreen.screens.first { $0.displayID == screenID } ?? NSScreen.screens.first ?? NSScreen.main! }

    /// The tab's rectangle on screen, where the panel grows from.
    var screenRect: CGRect {
        CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }

    func show(animated: Bool = false) {
        settleImmediately()
        guard animated, !Motion.reduce else {
            window.alphaValue = 1
            window.orderFrontRegardless()
            return
        }
        // Slides out of the edge, like the project tabs in ProjectTabs.reveal.
        let frame = window.frame
        var tucked = frame
        switch edge {
        case .right: tucked.origin.x += Self.thickness
        case .left: tucked.origin.x -= Self.thickness
        case .bottom: tucked.origin.y -= Self.thickness
        }
        window.setFrame(tucked, display: false)
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            window.animator().setFrame(frame, display: true)
            window.animator().alphaValue = 1
        }
    }

    func hide() {
        stopTimer()
        model.hovering = false
        model.plusHovered = false
        window.orderOut(nil)
    }

    /// The tab's rectangle on screen when it rests, without hover.
    var restingScreenRect: CGRect {
        let s = restingSize(for: edge, hovering: false)
        let c = restingCenter(edge: edge, position: position, size: s)
        return CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height)
    }

    // MARK: Resting position

    private func restingSize(for edge: ScreenEdge, hovering: Bool) -> CGSize {
        let t = Self.thickness + (hovering ? Self.hoverGrowth : 0)
        return edge == .bottom ? CGSize(width: Self.length, height: t) : CGSize(width: t, height: Self.length)
    }

    private func restingCenter(edge: ScreenEdge, position: CGFloat, size: CGSize) -> CGPoint {
        let vf = screen.visibleFrame
        // Project tabs go rightwards at the bottom and downwards on the sides.
        let x = vf.minX + size.width / 2 + position * (vf.width - size.width)
        let y = vf.minY + size.height / 2 + position * (vf.height - size.height)
        switch edge {
        case .right, .left:
            let side = edge == .right ? vf.maxX - size.width / 2 : vf.minX + size.width / 2
            return CGPoint(x: side, y: min(max(y, vf.minY + trailingRoom + size.height / 2), vf.maxY - leadingRoom - size.height / 2))
        case .bottom:
            return CGPoint(x: max(min(x, vf.maxX - trailingRoom - size.width / 2), vf.minX + leadingRoom + size.width / 2), y: vf.minY + size.height / 2)
        }
    }

    private func setRestingTarget() {
        targetSize = restingSize(for: edge, hovering: model.hovering)
        target = restingCenter(edge: edge, position: position, size: targetSize)
        wall = edge
    }

    private func settleImmediately() {
        setRestingTarget()
        center = target
        size = targetSize
        velocity = .zero
        model.liquid = false
        touched = true
        render()
    }

    // MARK: Physics

    private func startTimer() {
        guard timer == nil else { return }
        lastTick = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(1.0 / 30.0, now - lastTick)
        lastTick = now

        if Motion.reduce {
            center = target
            size = targetSize
            velocity = .zero
        } else {
            // Damped spring, in small steps for stability.
            let steps = 4
            let h = CGFloat(dt) / CGFloat(steps)
            let damping = 2 * dampingRatio * sqrt(stiffness)
            for _ in 0..<steps {
                let ax = stiffness * (target.x - center.x) - damping * velocity.dx
                let ay = stiffness * (target.y - center.y) - damping * velocity.dy
                velocity.dx += ax * h
                velocity.dy += ay * h
                center.x += velocity.dx * h
                center.y += velocity.dy * h
            }
            let k = min(1, CGFloat(dt) * 16)
            size.width += (targetSize.width - size.width) * k
            size.height += (targetSize.height - size.height) * k
        }
        render()

        let settled = hypot(target.x - center.x, target.y - center.y) < 0.3
            && hypot(velocity.dx, velocity.dy) < 2
            && abs(targetSize.width - size.width) < 0.3 && abs(targetSize.height - size.height) < 0.3
        if !dragging && settled && model.flare >= Self.flare {
            center = target
            size = targetSize
            velocity = .zero
            model.liquid = false
            stopTimer()
            render()
        }
    }

    /// Places the window and tells the view where to draw the tab and the edge.
    private func render() {
        var drawn = size
        if !Motion.reduce {
            // Stretch along the direction of movement, keeping roughly the same area.
            let sx = min(0.22, abs(velocity.dx) / 6000)
            let sy = min(0.22, abs(velocity.dy) / 6000)
            drawn.width *= (1 + sx) / (1 + sy * 0.6)
            drawn.height *= (1 + sy) / (1 + sx * 0.6)
        }
        var rect = CGRect(x: center.x - drawn.width / 2, y: center.y - drawn.height / 2, width: drawn.width, height: drawn.height)

        let vf = screen.visibleFrame
        // Let go, the tab flies to its edge and from then on stays glued to it: it wobbles along the edge, never off it.
        if !dragging {
            let gap: CGFloat = switch edge {
            case .right: vf.maxX - rect.maxX
            case .left: rect.minX - vf.minX
            case .bottom: rect.minY - vf.minY
            }
            if gap <= 0.5 { touched = true }
            if model.landed != touched { model.landed = touched }
            if touched {
                switch edge {
                case .right: rect.origin.x = vf.maxX - rect.width
                case .left: rect.origin.x = vf.minX
                case .bottom: rect.origin.y = vf.minY
                }
            }
            // The curves grow in over a few frames once it lands: in one frame they would pop.
            model.flare = touched ? min(Self.flare, model.flare + (Self.flare - model.flare) * 0.2 + 0.1) : Self.flare * (1 - min(1, gap / 6))
        }
        var local = rect.insetBy(dx: -Self.margin, dy: -Self.margin)
        if let wall {
            switch wall {
            case .right: local.size.width = max(local.width, vf.maxX + Self.margin - local.minX)
            case .left:
                let minX = min(local.minX, vf.minX - Self.margin)
                local.size.width += local.minX - minX
                local.origin.x = minX
            case .bottom:
                let minY = min(local.minY, vf.minY - Self.margin)
                local.size.height += local.minY - minY
                local.origin.y = minY
            }
        }
        local = local.integral
        // While it moves the window covers the screen and stays put: a window moved and resized every frame
        // showed the tab cut off or not at all, as the window server and SwiftUI draw out of step.
        let frame = timer != nil ? screen.frame : local
        model.gooRect = CGRect(x: local.minX - frame.minX, y: frame.maxY - local.maxY, width: local.width, height: local.height)

        model.tabRect = CGRect(x: rect.minX - frame.minX, y: frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        // The edge is a thick block just beyond the screen: invisible alone, it merges with the tab when close.
        let depth: CGFloat = 80, gap: CGFloat = 2
        switch wall {
        case .right?: model.wallRect = CGRect(x: vf.maxX + gap - frame.minX, y: model.gooRect.minY, width: depth, height: local.height)
        case .left?: model.wallRect = CGRect(x: vf.minX - gap - depth - frame.minX, y: model.gooRect.minY, width: depth, height: local.height)
        case .bottom?: model.wallRect = CGRect(x: model.gooRect.minX, y: frame.maxY - (vf.minY - gap), width: local.width, height: depth)
        case nil: model.wallRect = nil
        }
        // Without an edge (dragging far from all of them) the shape still tells the orientation.
        model.edge = wall ?? (rect.width > rect.height ? .bottom : (edge == .bottom ? .right : edge))
        (window.contentView as? TabDragView)?.tabRect = model.tabRect
        if window.frame != frame {
            // The model already holds the new place: SwiftUI lays it out now, not a frame later, and the window
            // server gets the new size and the new drawing together, so the tab neither jumps nor blinks.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            window.setFrame(frame, display: false)
            window.contentView?.layoutSubtreeIfNeeded()
            window.contentView?.display()
            CATransaction.commit()
        }
    }

    // MARK: Dragging

    func beginDrag(at mouse: CGPoint) {
        grabOffset = CGPoint(x: mouse.x - center.x, y: mouse.y - center.y)
    }

    func drag(to mouse: CGPoint) {
        if !dragging { onDragChanged(true) }
        dragging = true
        model.liquid = true
        // Dragged onto another display, the tab moves there and snaps to that display's edges.
        if let s = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) { screenID = s.displayID }
        let vf = screen.visibleFrame
        var free = CGPoint(x: mouse.x - grabOffset.x, y: mouse.y - grabOffset.y)
        free.x = min(max(free.x, vf.minX), vf.maxX)
        free.y = min(max(free.y, vf.minY), vf.maxY)

        let half = Self.thickness / 2
        let distances: [(ScreenEdge, CGFloat)] = [
            (.left, free.x - half - vf.minX),
            (.right, vf.maxX - free.x - half),
            (.bottom, free.y - half - vf.minY),
        ]
        let (nearest, distance) = distances.min { $0.1 < $1.1 }!
        targetSize = restingSize(for: nearest, hovering: false)
        wall = distance < Self.magnetRange + Self.margin ? nearest : nil
        // Keep the whole tab on screen at its current orientation: turning from the bottom back to
        // a side, a centre clamped only to the screen left half the vertical tab below its edge.
        free.x = min(max(free.x, vf.minX + targetSize.width / 2), vf.maxX - targetSize.width / 2)
        free.y = min(max(free.y, vf.minY + targetSize.height / 2), vf.maxY - targetSize.height / 2)

        // Inside the magnet range the edge pulls: weakly far away, strongly close.
        let m = min(1, max(0, 1 - distance / Self.magnetRange))
        let pull = m * m * m
        let rest = restingCenter(edge: nearest, position: 0, size: targetSize)
        switch nearest {
        case .right, .left: free.x += (rest.x - free.x) * pull
        case .bottom: free.y += (rest.y - free.y) * pull
        }
        target = free
        stiffness = 900
        dampingRatio = 0.7
        startTimer()
    }

    /// Settles on the nearest edge with a jelly-like wobble.
    func endDrag() {
        dragging = false
        let vf = screen.visibleFrame
        let distances: [(ScreenEdge, CGFloat)] = [(.left, center.x - vf.minX), (.right, vf.maxX - center.x), (.bottom, center.y - vf.minY)]
        edge = distances.min { $0.1 < $1.1 }!.0
        let s = restingSize(for: edge, hovering: false)
        let raw: CGFloat = edge == .bottom
            ? (center.x - s.width / 2 - vf.minX) / max(1, vf.width - s.width)
            : (center.y - s.height / 2 - vf.minY) / max(1, vf.height - s.height)
        position = min(1, max(0, raw))
        UserDefaults.standard.set(edge.rawValue, forKey: "tab.edge")
        UserDefaults.standard.set(position, forKey: "tab.position")
        if let id = screen.displayID { UserDefaults.standard.set(id, forKey: "tab.screen") }

        // Not landed before leaving the liquid shape: otherwise one frame shows the resting outline mid-air.
        touched = false
        model.landed = false
        model.liquid = false
        setRestingTarget()
        // Softer and slower than before (420, 0.42): the tab glides into place instead of snapping.
        stiffness = 220
        dampingRatio = 0.55
        startTimer()
        onDragChanged(false)
    }

    func setHover(_ on: Bool) {
        guard model.hovering != on, !dragging else { return }
        model.hovering = on
        let (oldTarget, oldSize) = (target, targetSize)
        setRestingTarget()
        // Nothing to move (hoverGrowth is 0): no timer, so the window keeps its size and is not hidden for a frame.
        guard target != oldTarget || targetSize != oldSize else { return }
        stiffness = 700
        dampingRatio = 0.55
        startTimer()
    }

    #if DEBUG
    /// Renders resting tabs and liquid drag stages to PNGs, then restores the saved state.
    func snapshots(into dir: URL) {
        func write(_ name: String) {
            guard let view = window.contentView else { return }
            view.layoutSubtreeIfNeeded()
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
            }
        }
        let saved = (edge, position)
        for e in [ScreenEdge.right, .left, .bottom] {
            edge = e
            position = 0.5
            settleImmediately()
            write("tab-\(e.rawValue)")
            let count = model.badge
            model.badge = 0
            write("tab-\(e.rawValue)-empty")
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { model.plusHovered = true }
            write("tab-\(e.rawValue)-plus")
            model.badge = count
            withTransaction(instant) { model.hovering = true }
            write("tab-\(e.rawValue)-hover")
            withTransaction(instant) { model.hovering = false; model.plusHovered = false }
            model.forceLiquid = true
            render()
            write("tab-\(e.rawValue)-liquid")
            model.forceLiquid = false
        }
        // Drag stages: approaching the right edge from far away.
        edge = .right
        settleImmediately()
        let vf = screen.visibleFrame
        for gap in [120.0, 40.0, 18.0, 8.0] {
            wall = gap < Self.magnetRange + Self.margin ? .right : nil
            size = restingSize(for: .right, hovering: false)
            center = CGPoint(x: vf.maxX - gap - size.width / 2, y: vf.midY)
            velocity = .zero
            render()
            write("tab-drag-\(Int(gap))")
        }
        (edge, position) = saved
        settleImmediately()
    }
    #endif
}

extension NSScreen {
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}

/// Handles clicks, drags and hover. Only the tab itself reacts; the rest of the window lets clicks through.
final class TabDragView: NSView {
    weak var controller: TabController?
    /// The tab's rectangle, top-left origin.
    var tabRect: CGRect = .zero
    private var downPoint = CGPoint.zero
    private var didDrag = false
    private var trackingArea: NSTrackingArea?

    /// Whether `point` (window coordinates) is on the plus, with some room around it.
    private func onPlus(_ point: CGPoint) -> Bool {
        MainActor.assumeIsolated {
            guard let model = controller?.model else { return false }
            let c = TabController.plusCenter(in: tabRect, edge: model.edge)
            let p = CGPoint(x: point.x, y: bounds.height - point.y)
            return hypot(p.x - c.x, p.y - c.y) <= 12
        }
    }

    private var hitRect: CGRect {
        CGRect(x: tabRect.minX, y: bounds.height - tabRect.maxY, width: tabRect.width, height: tabRect.height).insetBy(dx: -4, dy: -4)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        hitRect.contains(convert(point, from: superview)) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        NSCursor.closedHand.set()
        downPoint = NSEvent.mouseLocation
        didDrag = false
        MainActor.assumeIsolated { controller?.model.pressed = true }
        MainActor.assumeIsolated { controller?.beginDrag(at: downPoint) }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        if !didDrag, hypot(p.x - downPoint.x, p.y - downPoint.y) > 4 { didDrag = true }
        if didDrag { MainActor.assumeIsolated { controller?.drag(to: p) } }
        NSCursor.closedHand.set()
    }

    override func mouseUp(with event: NSEvent) {
        MainActor.assumeIsolated {
            controller?.model.pressed = false
            if didDrag { controller?.endDrag() }
            else if onPlus(convert(event.locationInWindow, from: nil)) { controller?.onPlus() }
            else { controller?.onClick() }
        }
        NSCursor.openHand.set()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    private func updateHover(_ event: NSEvent) {
        let inside = hitRect.contains(convert(event.locationInWindow, from: nil))
        let plus = inside && onPlus(convert(event.locationInWindow, from: nil))
        MainActor.assumeIsolated {
            controller?.setHover(inside)
            if controller?.model.plusHovered != plus { controller?.model.plusHovered = plus }
        }
        (inside ? NSCursor.openHand : NSCursor.arrow).set()
    }

    override func mouseMoved(with event: NSEvent) { updateHover(event) }
    override func mouseEntered(with event: NSEvent) { updateHover(event) }
    override func mouseExited(with event: NSEvent) {
        MainActor.assumeIsolated {
            controller?.setHover(false)
            controller?.model.plusHovered = false
        }
        NSCursor.arrow.set()
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { String(localized: "Abrir Kubo") }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [NSAccessibilityCustomAction(name: String(localized: "Nueva tarea")) { [weak self] in
            MainActor.assumeIsolated { self?.controller?.onPlus() }
            return true
        }]
    }
    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated { controller?.onClick() }
        return true
    }
    override func isAccessibilityElement() -> Bool { true }
}

struct EdgeTabView: View {
    @ObservedObject var model: TabModel

    var body: some View {
        let rect = model.tabRect
        ZStack(alignment: .topLeading) {
            // Catches clicks on the whole tab, edges included (see PanelRoot.clickable).
            Rectangle()
                .fill(Color.black.opacity(PanelRoot.clickable))
                .frame(width: rect.width + 8, height: rect.height + 8)
                .offset(x: rect.minX - 4, y: rect.minY - 4)
            if model.liquid || model.forceLiquid {
                // Only around the tab: blurring the whole screen every frame would be costly.
                let box = model.gooRect
                GooCanvas(tab: rect.offsetBy(dx: -box.minX, dy: -box.minY),
                          wall: model.wallRect?.offsetBy(dx: -box.minX, dy: -box.minY), edge: model.edge)
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
            } else if !model.landed {
                RoundedRectangle(cornerRadius: TabController.cornerRadius, style: .continuous).fill(Palette.tabBg)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            } else {
                // Same outline the panel shrinks into, so closing the panel ends without a jump.
                let outline = NotchShape(edge: model.edge, radius: TabController.cornerRadius, flare: model.flare)
                let frame = model.edge == .bottom ? rect.insetBy(dx: -model.flare, dy: 0) : rect.insetBy(dx: 0, dy: -model.flare)
                outline.fill(Palette.tabBg)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
            TabFace(edge: model.edge, badge: model.badge, showPlus: model.hovering, plusHovered: model.plusHovered)
                .opacity(model.pressed ? 0.6 : 1)
                .animation(.easeOut(duration: 0.1), value: model.pressed)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Draws the tab and the screen edge as liquid: blurred, then cut at half opacity,
/// so shapes that come close melt into each other.
struct GooCanvas: View {
    let tab: CGRect
    let wall: CGRect?
    var edge: ScreenEdge = .right

    /// 11 away from the edge, so tab and edge start to melt from farther; 7 when touching it.
    private var blur: CGFloat {
        guard let wall else { return 11 }
        let d = max(wall.minX - tab.maxX, tab.minX - wall.maxX, wall.minY - tab.maxY, tab.minY - wall.maxY, 0)
        return 7 + 4 * min(1, d / 30)
    }

    var body: some View {
        Canvas { context, _ in
            func shapes(_ ctx: inout GraphicsContext) {
                // Touching the edge, the crisp outline's own curves, so starting a drag changes nothing; they shrink as it leaves.
                let d = wall.map { max($0.minX - tab.maxX, tab.minX - $0.maxX, $0.minY - tab.maxY, tab.minY - $0.maxY, 0) } ?? .infinity
                let flare = TabController.flare * (1 - min(1, max(0, d - 2) / 6))  // 2: the wall's gap at rest
                let outline = edge == .bottom ? tab.insetBy(dx: -flare, dy: 0) : tab.insetBy(dx: 0, dy: -flare)
                ctx.fill(NotchShape(edge: edge, radius: TabController.cornerRadius, flare: flare).path(in: outline), with: .color(.black))
                if let wall { ctx.fill(Path(wall), with: .color(.black)) }
            }
            var body = context
            // No softening after the threshold: the edge stays as crisp as the resting outline.
            body.addFilter(.alphaThreshold(min: 0.5, color: Palette.tabBg))
            body.addFilter(.blur(radius: blur))
            body.drawLayer { shapes(&$0) }
        }
        .allowsHitTesting(false)
    }
}

/// Wordmark and today's count; with nothing for today, a plus instead of the count. Shared by the tab and by the panel while it grows from the tab.
/// Paddings: 10 on the outer side, 14 on the edge side, 16 along the edge.
struct TabFace: View {
    let edge: ScreenEdge
    let badge: Int
    /// The pointer is on the tab: the count turns into the plus, so a task can always be added.
    var showPlus = false
    var plusHovered = false

    private var vertical: Bool { edge != .bottom }

    private var padding: EdgeInsets {
        switch edge {
        case .right: return EdgeInsets(top: 16, leading: 10, bottom: 16, trailing: 14)
        case .left: return EdgeInsets(top: 16, leading: 14, bottom: 16, trailing: 10)
        case .bottom: return EdgeInsets(top: 10, leading: 16, bottom: 14, trailing: 16)
        }
    }

    var body: some View {
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        stack {
            // On the sides the count goes on top and the wordmark below.
            if vertical { TabCount(count: badge, plus: showPlus, highlighted: plusHovered); Spacer(minLength: 0) }
            KuboWordmark(horizontal: !vertical)
                .fill(Palette.tabFg)
                .frame(width: (vertical ? KuboWordmark.size.width : KuboWordmark.size.height) * 1.242,
                       height: (vertical ? KuboWordmark.size.height : KuboWordmark.size.width) * 1.242)
                .frame(width: vertical ? 18 : nil, height: vertical ? nil : 18)
                .accessibilityHidden(true)
            if !vertical { Spacer(minLength: 0); TabCount(count: badge, plus: showPlus, highlighted: plusHovered) }
        }
        .padding(padding)
    }
}

/// Today's pending count in a blue capsule; with nothing left, a plus. Used by the Kubo tab and the project tabs.
struct TabCount: View {
    let count: Int
    /// Show the plus in place of the count (it is always shown with nothing for today).
    var plus = false
    /// A circle around the plus, while the pointer is on it.
    var highlighted = false

    /// Drawn width, so a project tab can be sized before it is shown.
    nonisolated static func width(_ count: Int) -> CGFloat {
        guard count > 0 else { return 10 }
        guard count > 9 else { return 18 }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        return ceil(("9+" as NSString).size(withAttributes: [.font: font]).width) + 8
    }

    var body: some View {
        // The badge keeps its place while the plus shows, so nothing moves.
        ZStack {
            if count > 0 { badge.opacity(plus ? 0 : 1) }
            plusMark.opacity(count == 0 || plus ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.12), value: plus)
    }

    private var badge: some View {
        Text(count > 9 ? "9+" : "\(count)")
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(count)))
            .animation(Motion.snappy, value: count)
            .foregroundStyle(Palette.tabBadgeText)
            .padding(.horizontal, count > 9 ? 4 : 0)
            .frame(minWidth: 18, minHeight: 18)
            .background(Capsule().fill(Palette.tabBadge))
            .accessibilityLabel("\(count) tareas para hoy")
    }

    private var plusMark: some View {
        Image(systemName: "plus")
            .font(.system(size: 9 * 1.15 * 1.1, weight: .bold))
            .foregroundStyle(Palette.tabFg)
            .frame(width: 10, height: 10)
            .background(Circle().fill(Palette.tabFg.opacity(highlighted ? 0.2 : 0)).frame(width: 22, height: 22))
            .animation(.easeOut(duration: 0.12), value: highlighted)
            .accessibilityHidden(true)
    }
}


