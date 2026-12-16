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
    nonisolated static let nameSize: CGFloat = 13 * 1.1

    nonisolated static func length(of name: String, count: Int = 0) -> CGFloat {
        let font = NSFont.systemFont(ofSize: nameSize, weight: .medium)
        let text = (shortName(name) as NSString).size(withAttributes: [.font: font]).width
        return ceil(16 + 15 + 8 + text + countGap + TabCount.width(count) + 16)  // 15: the drawn width of the space icon
    }
    /// A compact tab, used when the full ones do not fit: paddings, icon and, if any, the count.
    nonisolated static func compactLength(count: Int) -> CGFloat {
        16 + 15 + (count > 0 ? 8 + TabCount.width(count) : 0) + 16
    }
    /// Between two tab bodies: both flares plus a hairline of air.
    nonisolated static let gap: CGFloat = 2 * TabController.flare + 2
    /// Air between the last tab body and the end of the screen (its flare takes 12 of it).
    nonisolated static let endMargin: CGFloat = 28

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
    /// Tabs that show only their icon and count, because not all full ones fit; hovering one shows it whole.
    private var compact: Set<UUID> = []
    private var fullLengths: [UUID: CGFloat] = [:]
    /// The compact tab under the pointer, laid out at its full length.
    private var hovered: UUID?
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
        fullLengths = Dictionary(uniqueKeysWithValues: docked.map { ($0.id, Self.length(of: $0.name, count: counts[$0.id] ?? 0)) })
        anchor = tab
        visibleFrame = screen.visibleFrame
        let small = docked.map { Self.compactLength(count: counts[$0.id] ?? 0) }
        let full = Self.fullCount(full: order.map { fullLengths[$0] ?? 0 }, compact: small, after: tab, edge: edge, in: visibleFrame)
        // Whole first: from the right at the bottom, from the top on the sides.
        let whole = edge == .bottom ? Set(order.suffix(full)) : Set(order.prefix(full))
        compact = Set(order).subtracting(whole)
        lengths = Dictionary(uniqueKeysWithValues: docked.enumerated().map { i, p in (p.id, whole.contains(p.id) ? fullLengths[p.id] ?? 0 : small[i]) })
        slots = slots(for: order)
        for (i, project) in docked.enumerated() {
            let isNew = windows[project.id] == nil
            let window = windows[project.id] ?? makeWindow(id: project.id)
            windows[project.id] = window
            let id = project.id
            (window.contentView as? ProjectTabHost)?.rootView = ProjectTabView(
                project: project, count: counts[id] ?? 0, edge: edge,
                undock: { [weak self] in self?.onUndock(id) }, newTask: { [weak self] in self?.onNewTask(id) },
                compact: compact.contains(id), fullLength: fullLengths[id] ?? 0, hover: { [weak self] in self?.hover(id, $0) })
            guard i < slots.count else { window.orderOut(nil); continue }
            Self.move(window, to: TabController.outline(of: slots[i], edge: edge), animated: animated && !isNew, edgeChanged: edgeChanged)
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
            Self.slideOut(window, to: frame, edge: edge, delay: 0.05 * Double(i).squareRoot())  // starts at 0, 50, 71, 87 ms…: each gap shorter
        }
    }

    /// A tab sliding out of the edge into `frame`, after `delay`. Shared with the pomodoro tab.
    static func slideOut(_ window: NSWindow, to frame: CGRect, edge: ScreenEdge, delay: Double) {
        var tucked = frame
        switch edge {
        case .right: tucked.origin.x += TabController.thickness
        case .left: tucked.origin.x -= TabController.thickness
        case .bottom: tucked.origin.y -= TabController.thickness
        }
        window.setFrame(tucked, display: false)
        window.alphaValue = 0
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
                window.animator().setFrame(frame, display: true)
                window.animator().alphaValue = 1
            }
        }
    }

    /// A compact tab grows to its full length while the pointer is on it; the ones after it slide along.
    private func hover(_ id: UUID, _ on: Bool) {
        guard compact.contains(id), dragID == nil, order.contains(id) else { return }
        hovered = on ? id : nil
        slots = slots(for: order)
        for (i, other) in order.enumerated() {
            guard let window = windows[other] else { continue }
            if i < slots.count {
                if !hidden && !window.isVisible { window.orderFrontRegardless() }
                slide(window, to: TabController.outline(of: slots[i], edge: edge))
            } else if other == id {
                // shortcut: the hovered tab itself does not fit grown, so it covers the ones before it; rare at the end of a full edge.
                var body = slots.last ?? anchor
                let full = fullLengths[id] ?? 0
                if edge == .bottom { body = CGRect(x: visibleFrame.maxX - Self.endMargin - full, y: body.minY, width: full, height: body.height) }
                else { body = CGRect(x: body.minX, y: visibleFrame.minY + Self.endMargin, width: body.width, height: full) }
                window.level = .statusBar + 1
                slide(window, to: TabController.outline(of: body, edge: edge))
            } else {
                window.orderOut(nil)  // pushed off the edge while another one is grown
            }
            if other != id || on == false { window.level = .statusBar }
        }
    }

    /// Where a tab goes after the Kubo tab moved: it slides along the edge; to another edge it fades out, moves and fades in.
    /// Shared with the pomodoro tab, so all of them move alike.
    static func move(_ window: NSWindow, to frame: CGRect, animated: Bool, edgeChanged: Bool) {
        if animated && !edgeChanged && window.isVisible {
            slide(window, to: frame)
        } else if animated && window.isVisible {
            // On another edge the shape changes too.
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
    }

    private func slide(_ window: NSWindow, to frame: CGRect) { Self.slide(window, to: frame) }

    private static func slide(_ window: NSWindow, to frame: CGRect) {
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
    /// The Kubo tab moves back to make room (TabController.trailingRoom); what still does not fit is left out.
    private func slots(for order: [UUID]) -> [CGRect] {
        Self.rects(lengths: order.map { ($0 == hovered && compact.contains($0) ? fullLengths[$0] : lengths[$0]) ?? 0 }, after: anchor, edge: edge, in: visibleFrame)
    }

    nonisolated static func rects(lengths: [CGFloat], after tab: CGRect, edge: ScreenEdge, in vf: CGRect) -> [CGRect] {
        var out: [CGRect] = []
        var forward = edge == .bottom ? tab.maxX + gap : tab.minY - gap
        for length in lengths {
            if edge == .bottom {
                guard forward + length <= vf.maxX - endMargin + 0.5 else { break }
                out.append(CGRect(x: forward, y: tab.minY, width: length, height: tab.height))
                forward += length + gap
            } else {
                guard forward - length >= vf.minY + endMargin - 0.5 else { break }
                out.append(CGRect(x: tab.minX, y: forward - length, width: tab.width, height: length))
                forward -= length + gap
            }
        }
        return out
    }

    /// How many tabs can show whole while the rest stay compact and the row still fits:
    /// the last ones at the bottom (right to left), the first ones on the sides (top to bottom).
    nonisolated static func fullCount(full: [CGFloat], compact: [CGFloat], after tab: CGRect, edge: ScreenEdge, in vf: CGRect) -> Int {
        let n = full.count
        return (0...n).last { k in
            let mixed = edge == .bottom ? Array(compact.prefix(n - k) + full.suffix(k)) : Array(full.prefix(k) + compact.dropFirst(k))
            return k == 0 || rects(lengths: mixed, after: tab, edge: edge, in: vf).count == n
        } ?? 0
    }

    /// Room the docked projects' tabs take after the Kubo tab, gaps included.
    nonisolated static func room(for projects: [Project], counts: [UUID: Int]) -> CGFloat {
        projects.filter(\.docked).reduce(endMargin) { $0 + gap + length(of: $1.name, count: counts[$1.id] ?? 0) }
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
    /// Only the icon and count, until the pointer makes the tab grow to `fullLength`.
    var compact = false
    var fullLength: CGFloat = 0
    var hover: (Bool) -> Void = { _ in }
    /// Mouse button down: the face dims at once, like the Kubo tab.
    var pressed = false
    @State private var plusHovered = false
    @State private var hovering = false

    var body: some View {
        let f = TabController.flare
        GeometryReader { geo in
            ZStack {
                NotchShape(edge: edge, radius: TabController.cornerRadius, flare: f).fill(Palette.tabBg)
                // Whole only once the window has grown enough to hold it.
                let along = edge == .bottom ? geo.size.width : geo.size.height
                ProjectTabFace(project: project, count: count, edge: edge, showPlus: hovering, plusHovered: plusHovered,
                               compact: compact && along < fullLength + 2 * f - 1)
                    .padding(edge == .bottom ? .horizontal : .vertical, f)
                    .opacity(pressed ? 0.6 : 1)
                    .animation(.easeOut(duration: 0.1), value: pressed)
            }
            .onContinuousHover { phase in
                guard case .active(let p) = phase else { hovering = false; plusHovered = false; hover(false); return }
                if !hovering { hover(true) }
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
    /// Only the icon and today's count: no name and no plus.
    var compact = false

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
            icon
            Text(ProjectTabs.shortName(project.name))
                .font(.system(size: ProjectTabs.nameSize, weight: .medium))
                .foregroundStyle(Palette.tabFg)
                .lineLimit(1)
                .fixedSize()  // already shortened; the tab is sized to fit it
        }
    }

    private var icon: some View {
        Image(systemName: project.symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(project.color)
    }

    /// Reads upwards on the sides, like the Kubo wordmark; the count stays upright.
    @ViewBuilder private var content: some View {
        if compact {
            let stack = edge == .bottom ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
            stack {
                if edge == .bottom { icon }
                if count > 0 { TabCount(count: count) }
                if edge != .bottom { icon }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if edge != .bottom {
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

