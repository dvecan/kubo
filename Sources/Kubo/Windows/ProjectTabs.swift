import AppKit
import SwiftUI

/// Projects taken out to the screen edge: one small tab each, in a row after the Kubo tab.
/// A click opens the panel filtered by that project; dragging one reorders them.
@MainActor
final class ProjectTabs {
    /// Longest name shown in full; longer ones end in "…".
    nonisolated static let maxNameLength = 20

    /// "Joureny Flow iteration V2" → "Joureny Flow iteraci…"
    nonisolated static func shortName(_ name: String) -> String {
        name.count > maxNameLength ? name.prefix(maxNameLength - 1).trimmingCharacters(in: .whitespaces) + "…" : name
    }

    /// Space between the name and the count: three times the one between icon and name.
    nonisolated static let countGap: CGFloat = 3 * 8

    /// Body length along the edge: paddings, icon, gap, the (short) name, gap and the count or plus.
    nonisolated static func length(of name: String, count: Int = 0) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let text = (shortName(name) as NSString).size(withAttributes: [.font: font]).width
        return ceil(16 + 15 + 8 + text + countGap + TabCount.width(count) + 16)  // 15: the drawn width of the space icon
    }
    /// Between two tab bodies: both flares plus a hairline of air.
    nonisolated static let gap: CGFloat = 2 * TabController.flare + 2

    var onOpen: (UUID) -> Void = { _ in }
    var onUndock: (UUID) -> Void = { _ in }
    /// A click on the plus: a new task for today in that project.
    var onNewTask: (UUID) -> Void = { _ in }

    /// Centre of the plus in a project tab's window (top-left origin): the body sits inside the flares.
    nonisolated static func plusCenter(size: CGSize, edge: ScreenEdge) -> CGPoint {
        let f = TabController.flare
        let body = CGRect(origin: .zero, size: size).insetBy(dx: edge == .bottom ? f : 0, dy: edge == .bottom ? 0 : f)
        return TabController.plusCenter(in: body, edge: edge)
    }
    /// The docked projects in their new order, after one was dragged to another place.
    var onReorder: ([UUID]) -> Void = { _ in }

    private var windows: [UUID: NSPanel] = [:]
    private var hidden = false
    /// Docked projects, in tab order, and where each tab rests.
    private var order: [UUID] = []
    private var slots: [CGRect] = []
    private var lengths: [UUID: CGFloat] = [:]
    private var anchor = CGRect.zero
    private var visibleFrame = CGRect.zero
    private var edge = ScreenEdge.right

    /// Places a tab for every docked project next to `tab` (the Kubo tab's resting rect).
    /// With `animated`, tabs already on screen slide to their new place.
    /// `counts`: today's pending tasks per project.
    func layout(_ projects: [Project], counts: [UUID: Int] = [:], after tab: CGRect, edge: ScreenEdge, screen: NSScreen, animated: Bool = false) {
        let docked = projects.filter(\.docked)
        for id in Set(windows.keys).subtracting(docked.map(\.id)) {
            windows.removeValue(forKey: id)?.orderOut(nil)
        }
        let edgeChanged = edge != self.edge
        self.edge = edge
        order = docked.map(\.id)
        lengths = Dictionary(uniqueKeysWithValues: docked.map { ($0.id, Self.length(of: $0.name, count: counts[$0.id] ?? 0)) })
        anchor = tab
        visibleFrame = screen.visibleFrame
        slots = slots(for: order)
        for (i, project) in docked.enumerated() {
            let isNew = windows[project.id] == nil
            let window = windows[project.id] ?? makeWindow(id: project.id)
            windows[project.id] = window
            let id = project.id
            (window.contentView as? ProjectTabHost)?.rootView = ProjectTabView(
                project: project, count: counts[id] ?? 0, edge: edge,
                undock: { [weak self] in self?.onUndock(id) }, newTask: { [weak self] in self?.onNewTask(id) })
            guard i < slots.count else { window.orderOut(nil); continue }
            let frame = TabController.outline(of: slots[i], edge: edge)
            if animated && !isNew && !edgeChanged && window.isVisible {
                slide(window, to: frame)
            } else if animated && window.isVisible {
                // On another edge the shape changes too: fade out, move, fade in.
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.12; window.animator().alphaValue = 0 }) {
                    MainActor.assumeIsolated {
                        window.setFrame(frame, display: true)
                        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; window.animator().alphaValue = 1 }
                    }
                }
            } else {
                window.setFrame(frame, display: false)
                window.alphaValue = 1
            }
            if !hidden { window.orderFrontRegardless() }
        }
    }

    func setHidden(_ hide: Bool) {
        hidden = hide
        for (id, window) in windows {
            if hide { window.orderOut(nil) } else if order.prefix(slots.count).contains(id) { window.orderFrontRegardless() }
        }
    }

    /// Where a project's tab rests (its body), for the panel to grow from and shrink into.
    func restingRect(_ id: UUID) -> CGRect? {
        guard let i = order.firstIndex(of: id), i < slots.count else { return nil }
        return slots[i]
    }

    /// Shows the tabs again after the panel closed: `except` at once (the panel just shrank into
    /// it), the others sliding out of the edge one after another.
    func reveal(except: UUID?) {
        hidden = false
        for (i, id) in order.prefix(slots.count).enumerated() {
            guard let window = windows[id] else { continue }
            let frame = TabController.outline(of: slots[i], edge: edge)
            window.setFrame(frame, display: false)
            if id == except || Motion.reduce {
                window.alphaValue = 1
                window.orderFrontRegardless()
                continue
            }
            var tucked = frame
            switch edge {
            case .right: tucked.origin.x += TabController.thickness
            case .left: tucked.origin.x -= TabController.thickness
            case .bottom: tucked.origin.y -= TabController.thickness
            }
            window.setFrame(tucked, display: false)
            window.alphaValue = 0
            window.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(i).squareRoot()) {  // starts at 0, 50, 71, 87 ms…: each gap shorter
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.28
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
                    window.animator().setFrame(frame, display: true)
                    window.animator().alphaValue = 1
                }
            }
        }
    }

    private func slide(_ window: NSWindow, to frame: CGRect) {
        guard window.frame != frame else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = Motion.reduce ? 0 : 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            window.animator().setFrame(frame, display: true)
        }
    }

    // MARK: Reordering

    private var dragID: UUID?
    private var dragStart = CGRect.zero

    fileprivate func beginDrag(_ id: UUID) {
        dragID = id
        dragStart = windows[id]?.frame ?? .zero
        windows[id]?.level = .statusBar + 1  // above the others while it moves
    }

    /// Moves the dragged tab along the edge by `delta`; the others slide out of its way.
    fileprivate func drag(by delta: CGVector) {
        guard let id = dragID, let window = windows[id] else { return }
        var frame = dragStart
        if edge == .bottom { frame.origin.x += delta.dx } else { frame.origin.y += delta.dy }
        window.setFrame(frame, display: true)
        // Try the tab at every place in the row and keep the one whose resting spot is closest.
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let others = order.filter { $0 != id }
        let best = (0...others.count).compactMap { place -> (order: [UUID], distance: CGFloat)? in
            var candidate = others
            candidate.insert(id, at: place)
            let spots = slots(for: candidate)
            guard place < spots.count else { return nil }
            return (candidate, hypot(spots[place].midX - center.x, spots[place].midY - center.y))
        }.min { $0.distance < $1.distance }
        guard let best, best.order != order else { return }
        order = best.order
        slots = slots(for: order)
        for (i, other) in order.enumerated() where other != id && i < slots.count {
            if let w = windows[other] { slide(w, to: TabController.outline(of: slots[i], edge: edge)) }
        }
    }

    fileprivate func endDrag() {
        guard let id = dragID, let window = windows[id], let i = order.firstIndex(of: id), i < slots.count else { return }
        dragID = nil
        window.level = .statusBar
        slide(window, to: TabController.outline(of: slots[i], edge: edge))
        onReorder(order)
    }

    fileprivate func click(_ id: UUID) { onOpen(id) }

    /// Bodies in a row after the Kubo tab: downwards on the sides, rightwards at the bottom.
    /// When the screen runs out, the rest go on the other side of the Kubo tab; what still
    /// does not fit is left out.
    private func slots(for order: [UUID]) -> [CGRect] {
        Self.rects(lengths: order.map { lengths[$0] ?? 0 }, after: anchor, edge: edge, in: visibleFrame)
    }

    nonisolated static func rects(lengths: [CGFloat], after tab: CGRect, edge: ScreenEdge, in vf: CGRect) -> [CGRect] {
        var out: [CGRect] = []
        var forward = edge == .bottom ? tab.maxX + gap : tab.minY - gap
        var backward = edge == .bottom ? tab.minX - gap : tab.maxY + gap
        for length in lengths {
            if edge == .bottom {
                if forward + length <= vf.maxX {
                    out.append(CGRect(x: forward, y: tab.minY, width: length, height: tab.height))
                    forward += length + gap
                } else if backward - length >= vf.minX {
                    out.append(CGRect(x: backward - length, y: tab.minY, width: length, height: tab.height))
                    backward -= length + gap
                } else { break }
            } else {
                if forward - length >= vf.minY {
                    out.append(CGRect(x: tab.minX, y: forward - length, width: tab.width, height: length))
                    forward -= length + gap
                } else if backward + length <= vf.maxY {
                    out.append(CGRect(x: tab.minX, y: backward, width: tab.width, height: length))
                    backward += length + gap
                } else { break }
            }
        }
        return out
    }

    #if DEBUG
    func snapshots(into dir: URL, name: String) {
        for (i, window) in windows.values.enumerated() {
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("project-tab-\(name)-\(i).png"))
        }
    }
    #endif

    private func makeWindow(id: UUID) -> NSPanel {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isFloatingPanel = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovable = false
        // Appear and disappear at once, together with the Kubo tab (no system fade).
        window.animationBehavior = .none
        let host = ProjectTabHost(rootView: ProjectTabView(project: Project(name: "", space: .work), count: 0, edge: .right, undock: {}, newTask: {}))
        host.id = id
        host.owner = self
        window.contentView = host
        return window
    }
}

/// A click opens the project; a drag moves the tab to another place in the row.
private final class ProjectTabHost: NSHostingView<ProjectTabView> {
    var id = UUID()
    weak var owner: ProjectTabs?
    private var downPoint = CGPoint.zero
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downPoint = NSEvent.mouseLocation
        dragging = false
        rootView.pressed = true
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        if !dragging, hypot(p.x - downPoint.x, p.y - downPoint.y) > 4 {
            dragging = true
            owner?.beginDrag(id)
        }
        if dragging { owner?.drag(by: CGVector(dx: p.x - downPoint.x, dy: p.y - downPoint.y)) }
        NSCursor.closedHand.set()
    }

    override func mouseUp(with event: NSEvent) {
        rootView.pressed = false
        if dragging { owner?.endDrag() }
        else if onPlus(convert(event.locationInWindow, from: nil)) { owner?.onNewTask(id) }
        else { owner?.click(id) }
        NSCursor.openHand.set()
    }

    /// Whether `point` (view coordinates) is on the plus, with some room around it.
    private func onPlus(_ point: CGPoint) -> Bool {
        let c = ProjectTabs.plusCenter(size: bounds.size, edge: rootView.edge)
        let y = isFlipped ? point.y : bounds.height - point.y
        return hypot(point.x - c.x, y - c.y) <= 12
    }

    override func accessibilityPerformPress() -> Bool {
        owner?.click(id)
        return true
    }
}

struct ProjectTabView: View {
    let project: Project
    let count: Int
    let edge: ScreenEdge
    let undock: () -> Void
    let newTask: () -> Void
    /// Mouse button down: the face dims at once, like the Kubo tab.
    var pressed = false
    @State private var plusHovered = false
    @State private var hovering = false

    var body: some View {
        let f = TabController.flare
        GeometryReader { geo in
            ZStack {
                NotchShape(edge: edge, radius: TabController.cornerRadius, flare: f).fill(Palette.tabBg)
                ProjectTabFace(project: project, count: count, edge: edge, showPlus: hovering, plusHovered: plusHovered)
                    .padding(edge == .bottom ? .horizontal : .vertical, f)
                    .opacity(pressed ? 0.6 : 1)
                    .animation(.easeOut(duration: 0.1), value: pressed)
            }
            .onContinuousHover { phase in
                guard case .active(let p) = phase else { hovering = false; plusHovered = false; return }
                hovering = true
                let c = ProjectTabs.plusCenter(size: geo.size, edge: edge)
                plusHovered = hypot(p.x - c.x, p.y - c.y) <= 12
            }
        }
        .onHover { ($0 ? NSCursor.openHand : NSCursor.arrow).set() }
        .contextMenu { Button("Quitar del borde", action: undock) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Abrir \(project.name)")
        .accessibilityValue(count > 0 ? String(localized: "\(count) tareas para hoy") : "")
        .accessibilityAction(named: "Nueva tarea", newTask)
    }
}

/// Icon and name, laid out in the tab's body. Also drawn by the panel while it grows from the tab.
struct ProjectTabFace: View {
    let project: Project
    let count: Int
    let edge: ScreenEdge
    /// The pointer is on the tab: the count turns into the plus.
    var showPlus = false
    var plusHovered = false

    var body: some View {
        // Same paddings as the Kubo tab: 10 outside, 14 on the edge side, 16 along the edge.
        let insets: EdgeInsets = switch edge {
        case .right: EdgeInsets(top: 16, leading: 10, bottom: 16, trailing: 14)
        case .left: EdgeInsets(top: 16, leading: 14, bottom: 16, trailing: 10)
        case .bottom: EdgeInsets(top: 10, leading: 16, bottom: 14, trailing: 16)
        }
        content.padding(insets)
    }

    private var label: some View {
        HStack(spacing: 8) {
            Image(systemName: project.symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(project.tabColor)
            Text(ProjectTabs.shortName(project.name))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.tabFg)
                .lineLimit(1)
                .fixedSize()  // already shortened; the tab is sized to fit it
        }
    }

    /// Reads upwards on the sides, like the Kubo wordmark; the count stays upright.
    @ViewBuilder private var content: some View {
        if edge != .bottom {
            VStack(spacing: ProjectTabs.countGap) {
                TabCount(count: count, plus: showPlus, highlighted: plusHovered)
                GeometryReader { geo in
                    label
                        .frame(width: geo.size.height, height: geo.size.width, alignment: .leading)
                        .rotationEffect(.degrees(-90))
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        } else {
            HStack(spacing: ProjectTabs.countGap) {
                label.frame(maxWidth: .infinity, alignment: .leading)
                TabCount(count: count, plus: showPlus, highlighted: plusHovered)
            }
        }
    }
}
